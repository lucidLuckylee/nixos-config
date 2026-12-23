// Rounded line boxes instead of rules and filled panels: around the editor,
// in its thinking-level colour, around each of the user's messages and around
// `!` commands, around Pi's dialogs and around the startup header. The theme
// leaves the panel backgrounds empty, so the boxes are all there is. Pi's
// footer moves into the editor box's edges: the model on the top one; the
// folder, the usage and a context meter on the bottom one.
import { execFile } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
	BashExecutionComponent,
	CustomEditor,
	type ExtensionAPI,
	type ExtensionContext,
	ExtensionEditorComponent,
	ExtensionInputComponent,
	ExtensionSelectorComponent,
	type KeybindingsManager,
	keyHint,
	keyText,
	LoginDialogComponent,
	OAuthSelectorComponent,
	type ReadonlyFooterDataProvider,
	rawKeyHint,
	SessionSelectorComponent,
	type Theme,
	TreeSelectorComponent,
	UserMessageComponent,
	VERSION,
} from "@earendil-works/pi-coding-agent";
import {
	type Component,
	Container,
	type EditorTheme,
	sliceByColumn,
	type TUI,
	type TuiMouseEvent,
	truncateToWidth,
	visibleWidth,
	wrapTextWithAnsi,
} from "@earendil-works/pi-tui";

type Paint = (text: string) => string;

// What the editor box carries on its edges. Both are for the inner width.
interface Edges {
	// A label for the right end of the top edge.
	top(paint: Paint): string;
	// The whole bottom edge.
	bottom(width: number, paint: Paint): string;
}

// The editor draws its two rules a little narrower and gets corners and sides.
class FramedEditor extends CustomEditor {
	private bottom = "";

	constructor(
		tui: TUI,
		theme: EditorTheme,
		keybindings: KeybindingsManager,
		private readonly edges: Edges,
	) {
		super(tui, theme, keybindings, { embedWorkingStatus: true });
	}

	// Text needs a cell of room from the box's sides.
	setPaddingX(padding: number) {
		super.setPaddingX(Math.max(1, padding));
	}

	// The rules keep Pi's scroll marks while the text is scrolled, and the
	// working status on the left of the top one.
	protected renderTopBorder(width: number, hiddenLineCount: number): string {
		const line = super.renderTopBorder(width, hiddenLineCount);
		const paint: Paint = (text) => this.borderColor(text);
		const label = this.edges.top(paint);
		const start = width - visibleWidth(label) - 3;
		if (hiddenLineCount > 0 || start < 30) return line;
		return `${sliceByColumn(line, 0, start)} ${label} ${paint("─")}`;
	}

	protected renderBottomBorder(width: number, hiddenLineCount: number): string {
		this.bottom =
			hiddenLineCount > 0
				? super.renderBottomBorder(width, hiddenLineCount)
				: this.edges.bottom(width, (text) => this.borderColor(text));
		return this.bottom;
	}

	render(width: number): string[] {
		const lines = super.render(Math.max(1, width - 2));
		// The autocomplete list comes after the bottom rule and stays outside.
		const end = lines.lastIndexOf(this.bottom);
		const edge = (text: string) => this.borderColor(text);
		return lines.map((line, i) => {
			if (i === 0) return edge("╭") + line + edge("╮");
			if (i < end) return edge("│") + line + edge("│");
			if (i === end) return edge("╰") + line + edge("╯");
			return ` ${line} `;
		});
	}

	handleMouse(event: TuiMouseEvent) {
		return super.handleMouse({ ...event, x: event.x - 1, width: event.width - 2 });
	}
}

// 1234 -> 1.2k, 28400000 -> 28M, as in Pi's footer.
function compact(count: number): string {
	if (count < 1000) return String(count);
	if (count < 10000) return `${(count / 1000).toFixed(1)}k`;
	if (count < 1000000) return `${Math.round(count / 1000)}k`;
	if (count < 10000000) return `${(count / 1000000).toFixed(1)}M`;
	return `${Math.round(count / 1000000)}M`;
}

// A level meter on the line itself (after interior.dev's Segment Meter): a
// segment's colour comes from where it sits, cyan, then amber from 70 % and
// red from 90 %, and what is still free is dashed instead of empty.
function meter(percent: number, segments: number, theme: Theme): string {
	const filled = Math.min(segments, Math.max(percent > 0 ? 1 : 0, Math.round((percent / 100) * segments)));
	return Array.from({ length: segments }, (_, i) => {
		if (i >= filled) return theme.fg("border", "╌");
		const share = (i + 1) / segments;
		return theme.fg(share > 0.9 ? "error" : share > 0.7 ? "warning" : "accent", "━");
	}).join("");
}

// "─ left ─ left ────── right ─ right ─": labels sit in gaps of the rule. When
// they do not all fit, the ones named first in `dropOrder` go first.
function ruleWithLabels(
	width: number,
	left: Record<string, string>,
	right: Record<string, string>,
	dropOrder: string[],
	paint: Paint,
): string {
	const build = (skip: Set<string>) => {
		const labels = (group: Record<string, string>) =>
			Object.entries(group)
				.filter(([name, label]) => label && !skip.has(name))
				.map(([, label]) => ` ${label} `);
		const [start, end] = [labels(left).join(paint("─")), labels(right).join(paint("─"))];
		return { start, end, room: width - 2 - visibleWidth(start) - visibleWidth(end) };
	};
	const skip = new Set<string>();
	let line = build(skip);
	for (const name of dropOrder) {
		if (line.room >= 1) break;
		skip.add(name);
		line = build(skip);
	}
	return paint("─") + line.start + paint("─".repeat(Math.max(0, line.room))) + line.end + paint("─");
}

// How much of the Claude subscription's 5-hour and weekly windows is used.
// Claude Code reports it with every reply, so the sessions share the latest
// report in a file, and when that is older than ten minutes a session asks
// for a new one with a reply of a few tokens from the smallest model.
type Limits = Record<string, { utilization?: number; resetsAt?: number } | undefined>;
const LIMITS_FILE = join(process.env.XDG_RUNTIME_DIR ?? tmpdir(), "pi-limits.json");
const LIMITS_MAX_AGE = 10 * 60_000;
// Nerd Font marks for the two windows: an hourglass (nf-md-timer_sand) for the
// 5 hours and a week's calendar (nf-md-calendar_week) for the 7 days.
const HOURGLASS = "\u{f051f}";
const WEEK = "\u{f0a33}";

function subscriptionLimits(onChange: () => void) {
	let known: { at: number; windows: Limits } | undefined;
	let asked = 0;
	const save = (windows: Limits) => {
		known = { at: Date.now(), windows };
		writeFileSync(LIMITS_FILE, JSON.stringify(known));
		onChange();
	};
	const ask = () => {
		asked = Date.now();
		// As in web-search.ts: nothing of the user's setup, and no API key.
		const { ANTHROPIC_API_KEY: _key, ...env } = process.env;
		execFile(
			"claude",
			[
				"-p", ".",
				"--model", "claude-haiku-5-5",
				"--system-prompt", "Reply with OK.",
				"--tools", "",
				"--setting-sources", "",
				"--strict-mcp-config",
				"--disable-slash-commands",
				"--no-session-persistence",
				"--output-format", "stream-json",
				"--verbose",
			],
			{ cwd: tmpdir(), env },
			(_error, stdout) => {
				const line = stdout.split("\n").find((line) => line.includes('"rate_limit_event"'));
				const windows = line && JSON.parse(line).rate_limit_info?.unifiedWindows;
				if (windows) save(windows);
			},
		);
	};
	return {
		get: () => known?.windows,
		save,
		// Another session's report, or a new one when all are old.
		refresh(mayAsk: boolean) {
			try {
				const shared = JSON.parse(readFileSync(LIMITS_FILE, "utf8"));
				if (shared.at > (known?.at ?? 0)) {
					known = shared;
					onChange();
				}
			} catch {}
			if (mayAsk && Date.now() - Math.max(known?.at ?? 0, asked) > LIMITS_MAX_AGE) ask();
		},
	};
}

// Pi's footer, as labels for the editor's edges.
function footerEdges(
	pi: ExtensionAPI,
	ctx: ExtensionContext,
	tui: TUI,
	branch: () => string | null,
	limits: () => Limits | undefined,
): Edges {
	const theme = () => ctx.ui.theme;
	const dim = (text: string) => theme().fg("dim", text);

	// Summing the usage scans the whole session, and this runs every frame.
	let totals = { leaf: "", input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cost: 0, hit: undefined as number | undefined };
	const usage = () => {
		const leaf = `${ctx.sessionManager.getSessionId()}:${ctx.sessionManager.getLeafId()}`;
		if (leaf === totals.leaf) return totals;
		totals = { leaf, input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cost: 0, hit: undefined };
		for (const entry of ctx.sessionManager.getEntries() as any[]) {
			const assistant = entry.type === "message" && entry.message.role === "assistant";
			const used = entry.type === "message" ? entry.message.usage : entry.usage;
			if (!used || (entry.type === "message" && !assistant && entry.message.role !== "toolResult")) continue;
			totals.input += used.input ?? 0;
			totals.output += used.output ?? 0;
			totals.cacheRead += used.cacheRead ?? 0;
			totals.cacheWrite += used.cacheWrite ?? 0;
			totals.cost += used.cost?.total ?? 0;
			const prompt = (used.input ?? 0) + (used.cacheRead ?? 0) + (used.cacheWrite ?? 0);
			if (assistant) totals.hit = prompt > 0 ? (used.cacheRead / prompt) * 100 : undefined;
		}
		return totals;
	};

	// A figure that just changed is lit for a moment (after interior.dev's
	// Value Flash): never on first paint, and once, not in a loop.
	const seen = new Map<string, { text: string; until: number }>();
	const lit = (name: string, text: string) => {
		const last = seen.get(name);
		const until = last && last.text !== text ? Date.now() + 900 : (last?.until ?? 0);
		if (last && last.text !== text) setTimeout(() => tui.requestRender(), 950);
		seen.set(name, { text, until });
		return Date.now() < until ? theme().fg("accent", text) : dim(text);
	};

	return {
		top(paint) {
			const model = ctx.model;
			if (!model) return dim("no model");
			if (!model.reasoning) return dim(model.id);
			const level = pi.getThinkingLevel();
			return `${dim(`${model.id} ·`)} ${paint(level === "off" ? "thinking off" : level)}`;
		},

		bottom(width, paint) {
			const home = process.env.HOME ?? "";
			const cwd = home && ctx.cwd.startsWith(home) ? `~${ctx.cwd.slice(home.length)}` : ctx.cwd;
			const name = pi.getSessionName();
			const place = `${cwd}${branch() ? ` (${branch()})` : ""}${name ? ` • ${name}` : ""}`;

			const used = usage();
			// On the subscription the tokens cost nothing; what counts is how
			// much of the 5-hour and the weekly limit is used.
			const subscription = ctx.model?.provider === "claude-code";
			const limit = (name: string, window: string) => {
				const share = limits()?.[window]?.utilization;
				if (share === undefined) return "";
				// A short meter like the context's, in place of a number.
				return `${dim(name)} ${meter(share * 100, 8, theme())}`;
			};
			// When the 5-hour window starts over, as a time of day.
			const reset = (limits()?.five_hour?.resetsAt ?? 0) * 1000;
			const resets = reset > Date.now() ? dim(` ↻ ${new Date(reset).toTimeString().slice(0, 5)}`) : "";
			const tokens = subscription ? [] : [
				used.input && `↑${compact(used.input)}`,
				used.output && `↓${compact(used.output)}`,
				used.cacheRead && `R${compact(used.cacheRead)}`,
				used.cacheWrite && `W${compact(used.cacheWrite)}`,
				used.hit !== undefined && `CH${used.hit.toFixed(1)}%`,
			].filter(Boolean);

			const context = ctx.getContextUsage();
			const window = context?.contextWindow ?? ctx.model?.contextWindow ?? 0;
			const percent = context?.percent ?? undefined;
			const tone = percent === undefined || percent <= 70 ? "dim" : percent > 90 ? "error" : "warning";
			const auto = pi.getSettings().compaction?.enabled === false ? "" : " (auto)";
			const level = `${percent === undefined ? "?" : `${percent.toFixed(1)}%`}/${compact(window)}${auto}`;

			return ruleWithLabels(
				width,
				{ place: dim(truncateToWidth(place, Math.max(10, Math.floor(width / 3)), "…")) },
				{
					tokens: tokens.length ? dim(tokens.join(" ")) : "",
					limits: subscription ? [limit(HOURGLASS, "five_hour") && limit(HOURGLASS, "five_hour") + resets, limit(WEEK, "seven_day")].filter(Boolean).join(dim(" · ")) : "",
					cost: used.cost && !subscription ? lit("cost", `$${used.cost.toFixed(3)}`) : "",
					context: `${meter(percent ?? 0, 16, theme())} ${tone === "dim" ? lit("context", level) : theme().fg(tone, level)}`,
				},
				["tokens", "place", "cost", "limits"],
				paint,
			);
		},
	};
}

// Pi's startup header as a box: the version on the top edge and the main keys
// inside. Ctrl+O lists all keys, as it does in Pi's own header; the list is
// Pi's, with the key of task-tree.ts added.
function startupHeader(theme: () => Theme): Component & { setExpanded(expanded: boolean): void } {
	const brief = () => [
		keyHint("app.interrupt", "interrupt"),
		rawKeyHint(`${keyText("app.clear")}/${keyText("app.exit")}`, "clear/exit"),
		rawKeyHint("/", "commands"),
		rawKeyHint("!", "bash"),
		rawKeyHint("alt+o", "steps"),
	];
	const full = () => [
		keyHint("app.interrupt", "to interrupt"),
		keyHint("app.clear", "to clear"),
		rawKeyHint(`${keyText("app.clear")} twice`, "to exit"),
		keyHint("app.exit", "to exit (empty)"),
		keyHint("app.suspend", "to suspend"),
		keyHint("tui.editor.deleteToLineEnd", "to delete to end"),
		keyHint("app.thinking.cycle", "to cycle thinking level"),
		rawKeyHint(`${keyText("app.model.cycleForward")}/${keyText("app.model.cycleBackward")}`, "to cycle models"),
		keyHint("app.model.select", "to select model"),
		rawKeyHint("alt+o", "to list tool steps"),
		keyHint("app.tools.expand", "to expand tools"),
		keyHint("app.thinking.toggle", "to expand thinking"),
		keyHint("app.editor.external", "for external editor"),
		rawKeyHint("/", "for commands"),
		rawKeyHint("!", "to run bash"),
		rawKeyHint("!!", "to run bash (no context)"),
		keyHint("app.message.followUp", "to queue follow-up"),
		keyHint("app.message.dequeue", "to edit all queued messages"),
		keyHint("app.clipboard.pasteImage", "to paste images or text"),
		rawKeyHint("drop files", "to attach"),
	];
	const about = "Pi can explain its own features and look up its docs. Ask it how to use or extend Pi.";

	// Filled column by column, as wide as the widest cell.
	const columns = (cells: string[], width: number) => {
		const wide = Math.max(...cells.map((cell) => visibleWidth(cell))) + 3;
		const count = Math.max(1, Math.floor((width + 3) / wide));
		const rows = Math.ceil(cells.length / count);
		return Array.from({ length: rows }, (_, row) =>
			Array.from({ length: count }, (_, column) => cells[column * rows + row] ?? "")
				.map((cell) => cell + " ".repeat(wide - visibleWidth(cell)))
				.join("")
				.trimEnd(),
		);
	};

	let expanded = false;
	let rendered: string[] = [];
	return {
		setExpanded(value) {
			expanded = value;
		},
		render(width) {
			const inner = Math.max(1, width - 4);
			const paint: Paint = (text) => theme().fg("border", text);
			const dim = (text: string) => theme().fg("dim", text);
			const body = expanded
				? [...columns(full(), inner), "", ...wrapTextWithAnsi(dim(about), inner)]
				: wrapTextWithAnsi(brief().join(theme().fg("muted", " · ")), inner);
			const edge = ruleWithLabels(
				width - 2,
				{ name: `${theme().fg("accent", theme().bold("pi"))} ${dim(`v${VERSION}`)}` },
				{ more: keyHint("app.tools.expand", expanded ? "less" : "more") },
				["more"],
				paint,
			);
			const lines = [
				paint("╭") + edge + paint("╮"),
				...body.map((line) => `${paint("│")} ${truncateToWidth(line, inner, "…", true)} ${paint("│")}`),
				paint(`╰${"─".repeat(Math.max(0, width - 2))}╯`),
			];
			// The same array back while the lines are the same ones.
			if (lines.length !== rendered.length || lines.some((line, i) => line !== rendered[i])) rendered = lines;
			return rendered;
		},
		invalidate() {},
	};
}

// Pi has no hook for how these are drawn, so their render is replaced: the
// lines come out two cells narrower, and the line at `top` and the last one,
// both without text, become the box's top and bottom. Any other shape than
// the one expected is left as Pi drew it.
const zoneMarks = /^(?:\x1b\]133;[A-C]\x07)*/;
const plain = (line: string) => line.replace(zoneMarks, "").replace(/\x1b\[[0-9;]*m/g, "");
const original = Symbol.for("holo.render");
const framed = new WeakMap<readonly string[], string[]>();

function frameRender(
	proto: any,
	shape: (self: any, lines: readonly string[]) => { top: number; paint: (text: string) => string } | undefined,
) {
	proto[original] ??= proto.render;
	proto.render = function (width: number): readonly string[] {
		const lines: readonly string[] = proto[original].call(this, Math.max(1, width - 2));
		const known = framed.get(lines);
		if (known) return known;
		const found = lines.length >= 3 ? shape(this, lines) : undefined;
		if (!found) return proto[original].call(this, width);
		const { top, paint } = found;
		const edge = "─".repeat(Math.max(0, width - 2));
		const boxed = lines.map((line, i) => {
			if (i < top) return line;
			// The terminal's prompt-zone marks stay at the start of their line.
			const marks = zoneMarks.exec(line)![0];
			if (i === top) return marks + paint(`╭${edge}╮`);
			if (i === lines.length - 1) return marks + paint(`╰${edge}╯`);
			return paint("│") + truncateToWidth(line, width - 2, "", true) + paint("│");
		});
		framed.set(lines, boxed);
		return boxed;
	};
}

const blank = (line: string) => plain(line).trim() === "";
const rule = (line: string) => /^─+$/.test(plain(line));

// The dialogs whose first line of text is their title.
const titled = [
	ExtensionSelectorComponent,
	ExtensionInputComponent,
	ExtensionEditorComponent,
	SessionSelectorComponent,
	TreeSelectorComponent,
	OAuthSelectorComponent,
	LoginDialogComponent,
];

// Pi shows its dialogs (/settings, /model, /resume, what extensions ask) in
// the editor's place, between two rules. They have no hook either, so the
// container that holds the editor gets a render of its own: what is drawn
// from a rule down to a rule on the last line becomes a box, with the title
// and what stands at the right of the title's line on the top edge and the
// blank lines at both ends left out. The editor and anything of another shape
// are drawn as they are.
function frameDialogs(slot: Container, theme: () => Theme) {
	const { render, handleMouse } = Container.prototype;
	type Box = { boxed: string[]; rows: number[]; height: number };
	const boxes = new WeakMap<readonly string[], Box>();
	const unframed = new WeakSet<Component>();
	let shown: Box | undefined;

	const box = (dialog: Component, lines: readonly string[], width: number): Box | undefined => {
		const inner = width - 4;
		const top = lines.findIndex(rule);
		let last = lines.length - 1;
		if (top < 0 || top === last || !rule(lines[last])) return undefined;
		const paint: Paint = (text) => theme().fg("borderAccent", text);

		let first = top + 1;
		while (first < last && blank(lines[first])) first++;
		let edge = paint("─".repeat(width - 2));
		const text = plain(lines[first]);
		// What is set against the right end of the title's line.
		const flush = visibleWidth(text) === inner && !text.endsWith(" ");
		const [, aside = ""] = (flush && /\S\s{2,}(\S.*)$/.exec(text)) || [];
		const title = text.slice(0, text.length - aside.length).trim();
		if (titled.some((kind) => dialog instanceof kind) && first < last && visibleWidth(title) + 6 <= width) {
			const right = visibleWidth(aside);
			edge = ruleWithLabels(
				width - 2,
				{ title: theme().fg("accent", theme().bold(title)) },
				{ aside: right ? sliceByColumn(lines[first], inner - right, right, true) : "" },
				["aside"],
				paint,
			);
			first++;
			// A rule below nothing but the title would double the edge.
			while (first < last && (blank(lines[first]) || rule(lines[first]))) first++;
		}
		while (last > first && blank(lines[last - 1])) last--;

		// `rows` says which of Pi's lines a line of the box shows, for the mouse.
		const rows = [...Array.from({ length: top }, (_, i) => i), -1];
		const boxed = [...lines.slice(0, top).map((line) => `  ${line}`), paint("╭") + edge + paint("╮")];
		for (let i = first; i < last; i++) {
			rows.push(i);
			boxed.push(
				rule(lines[i])
					? paint(`├${"─".repeat(width - 2)}┤`)
					: `${paint("│")} ${lines[i]}${" ".repeat(Math.max(0, inner - visibleWidth(lines[i])))} ${paint("│")}`,
			);
		}
		boxed.push(paint(`╰${"─".repeat(width - 2)}╯`));
		return { boxed, rows, height: lines.length };
	};

	slot.render = (width) => {
		const dialog = slot.children[0];
		shown = undefined;
		if (width < 12 || slot.children.length !== 1 || dialog instanceof CustomEditor || unframed.has(dialog)) {
			return render.call(slot, width);
		}
		const lines = render.call(slot, width - 4);
		shown = boxes.get(lines) ?? box(dialog, lines, width);
		if (shown) boxes.set(lines, shown);
		else unframed.add(dialog);
		return shown?.boxed ?? render.call(slot, width);
	};
	slot.handleMouse = (event) => {
		if (!shown) return handleMouse.call(slot, event);
		const [x, y, width] = [event.x - 2, shown.rows[event.y] ?? -1, event.width - 4];
		if (x < 0 || x >= width || y < 0) return undefined;
		return handleMouse.call(slot, { ...event, x, y, width, height: shown.height });
	};
}

export default function (pi: ExtensionAPI) {
	let slot: Container | undefined;
	let limits: ReturnType<typeof subscriptionLimits> | undefined;
	let limitsTimer: ReturnType<typeof setInterval> | undefined;

	pi.on("session_start", (_event, ctx) => {
		if (ctx.mode !== "tui") return;
		// The footer's two lines are on the editor's edges now; what other
		// extensions report as their status keeps its line below.
		let footer: ReadonlyFooterDataProvider | undefined;
		ctx.ui.setFooter((tui, _theme, data) => {
			footer = data;
			const stop = data.onBranchChange(() => tui.requestRender());
			return {
				render: (width: number) => {
					const statuses = [...data.getExtensionStatuses()].sort(([a], [b]) => a.localeCompare(b));
					return statuses.length ? [truncateToWidth(statuses.map(([, text]) => text).join(" "), width)] : [];
				},
				invalidate() {},
				dispose: stop,
			};
		});
		let ui: TUI | undefined;
		let editor: FramedEditor | undefined;
		ctx.ui.setEditorComponent((tui, theme, keybindings) => {
			ui = tui;
			editor = new FramedEditor(
				tui,
				theme,
				keybindings,
				footerEdges(pi, ctx, tui, () => footer?.getGitBranch() ?? null, () => limits?.get()),
			);
			return editor;
		});
		limits = subscriptionLimits(() => ui?.requestRender());
		const refresh = () => limits?.refresh(ctx.model?.provider === "claude-code");
		refresh();
		clearInterval(limitsTimer);
		limitsTimer = setInterval(refresh, 60_000);
		limitsTimer.unref();
		// The editor is in place now, in the container the dialogs are shown in.
		slot = ui?.children.find(
			(child): child is Container => child instanceof Container && child.children.includes(editor!),
		);
		if (slot) frameDialogs(slot, () => ctx.ui.theme);
		if (pi.getSettings().quietStartup !== true) ctx.ui.setHeader(() => startupHeader(() => ctx.ui.theme));
		// A turning arc, not dots, says that Pi is working.
		ctx.ui.setWorkingIndicator({
			frames: ["◜", "◝", "◞", "◟"].map((frame) => ctx.ui.theme.fg("accent", frame)),
			intervalMs: 110,
		});
		// A user message is padded with a blank line above and below.
		frameRender(UserMessageComponent.prototype, (_self, lines) =>
			blank(lines[0]) && blank(lines.at(-1)!)
				? { top: 0, paint: (text) => ctx.ui.theme.fg("border", text) }
				: undefined,
		);
		// A `!` command sits between two rules, below a blank line.
		frameRender(BashExecutionComponent.prototype, (self, lines) =>
			rule(lines[1]) && rule(lines.at(-1)!)
				? { top: 1, paint: (text) => ctx.ui.theme.fg(self.colorKey, text) }
				: undefined,
		);
	});

	pi.on("message_end", (event) => {
		const report = (event.message as any).diagnostics?.find((d: any) => d.type === "claude-code.rate-limit");
		if (report?.details?.unifiedWindows) limits?.save(report.details.unifiedWindows);
	});

	pi.on("session_shutdown", () => {
		clearInterval(limitsTimer);
		for (const { prototype } of [UserMessageComponent, BashExecutionComponent] as any[]) {
			if (prototype[original]) prototype.render = prototype[original];
		}
		if (slot) {
			delete (slot as Partial<Container>).render;
			delete (slot as Partial<Container>).handleMouse;
		}
	});
}
