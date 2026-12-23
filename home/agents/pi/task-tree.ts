// Keeps the transcript short: the tool calls up to the next task or message
// fold into one "▸ 5 steps" summary, and thinking is hidden. A click on the
// summary lists the steps (Alt+O does it for every summary), a click on a step
// (or Ctrl+O for all) brings back Pi's full rendering. The task list itself is
// a one-line stepper in a row of its own at the top; a click drops it down in
// full.
import { homedir } from "node:os";
import type { AgentMessage } from "@earendil-works/pi-agent-core";
import { StringEnum } from "@earendil-works/pi-ai";
import {
	type ExtensionAPI,
	type ExtensionContext,
	formatReadLineRange,
	type Theme,
} from "@earendil-works/pi-coding-agent";
import {
	type Component,
	Container,
	isViewportTUI,
	ScrollView,
	Text,
	type TUI,
	type TuiMouseEvent,
	truncateToWidth,
	VStack,
	visibleWidth,
} from "@earendil-works/pi-tui";
import { Type } from "typebox";

interface Task {
	title: string;
	status: "pending" | "active" | "done";
	minutes?: number;
}

// The first line, with the home directory and Nix store hashes shortened.
const firstLine = (text: unknown) => {
	const lines = String(text ?? "").trim().split("\n");
	return (lines.length > 1 ? `${lines[0]} …` : lines[0])
		.replaceAll(homedir(), "~")
		.replace(/\/nix\/store\/[a-z0-9]{32}-/g, "/nix/store/…-");
};

function toolSummary(toolName: string, args: any, theme: Theme): string {
	const title = (text: string) => theme.fg("toolTitle", theme.bold(text));
	const path = firstLine(args?.path);
	switch (toolName) {
		case "bash":
			return `${title("$")} ${theme.fg("muted", firstLine(args?.command))}`;
		case "read":
			return `${title("read")} ${theme.fg("muted", path + formatReadLineRange(args?.offset, args?.limit))}`;
		case "edit":
		case "write":
			return `${title(toolName)} ${theme.fg("muted", path)}`;
		case "web_search":
			return `${title("search")} ${theme.fg("muted", firstLine(args?.query))}`;
		case "choose":
			return `${title("choose")} ${theme.fg("muted", firstLine(args?.question))}`;
		case "subagent":
			return `${title(`agent ${args?.model ?? ""}`)} ${theme.fg("muted", firstLine(args?.task))}`;
		case "codemode":
			return `${title("codemode")} ${theme.fg("muted", firstLine(String(args?.code ?? "").replace(/^\/\/ @options.*\n/, "")))}`;
		default: {
			const json = JSON.stringify(args ?? {});
			return `${title(toolName)} ${theme.fg("muted", json === "{}" ? "" : json)}`;
		}
	}
}

function taskLine(task: Task, theme: Theme): string {
	if (task.status === "done") return `${theme.fg("success", "✓")} ${theme.fg("dim", task.title)}`;
	if (task.status === "active") return theme.fg("warning", `● ${theme.bold(task.title)}`);
	return `${theme.fg("dim", "○")} ${theme.fg("muted", task.title)}`;
}

const taskMark = (task: Task, theme: Theme) =>
	task.status === "done" ? theme.fg("success", "✓") : theme.fg("dim", "○");

// Plain text cut to a width. truncateToWidth ends what it cuts with a colour
// reset, which would also end the styling around it.
function clip(text: string, width: number): string {
	if (visibleWidth(text) <= width) return text;
	let cut = "";
	for (const char of text) {
		if (visibleWidth(cut + char) > width - 1) break;
		cut += char;
	}
	return `${cut}…`;
}

// A rounded line box around lines, `width` wide.
function frame(lines: readonly string[], width: number, paint: (text: string) => string): string[] {
	const inner = Math.max(1, width - 4);
	return [
		paint(`╭${"─".repeat(inner + 2)}╮`),
		...lines.map((line) => `${paint("│")} ${truncateToWidth(line, inner, "…", true)} ${paint("│")}`),
		paint(`╰${"─".repeat(inner + 2)}╯`),
	];
}

// "╰─ ✓  ✓  ● Design  ○ Test  ○ ───── 2/5 ─╯": labels on a line edge, as on the
// editor's box, which this closes the screen against. Finished tasks are
// ticks, the active one is amber, and the tasks ahead are named for as long
// as whole titles fit. `open` makes it the top edge of the dropped list's box.
function taskBar(tasks: Task[], width: number, theme: Theme, times: string, open = false): string {
	const count = `${tasks.filter((task) => task.status === "done").length}/${tasks.length}${times}`;
	const active = tasks.findIndex((task) => task.status === "active");

	// Left after the corners, the count, the gaps and the marks.
	let room = width - visibleWidth(count) - 8 - 2 * (tasks.length - 1) - tasks.length;
	const titles = tasks.map(() => "");
	if (active >= 0) {
		titles[active] = clip(tasks[active].title, Math.max(1, room - 1));
		room -= visibleWidth(titles[active]) + 1;
	}
	for (const [i, task] of tasks.entries()) {
		if (task.status !== "pending") continue;
		if (visibleWidth(task.title) + 1 > room) break;
		titles[i] = task.title;
		room -= visibleWidth(task.title) + 1;
	}

	const line = tasks
		.map((task, i) => (titles[i] ? taskLine({ ...task, title: titles[i] }, theme) : taskMark(task, theme)))
		.join("  ");
	const paint = (text: string) => theme.fg("border", text);
	const rule = "─".repeat(Math.max(0, width - visibleWidth(line) - visibleWidth(count) - 8));
	const [left, right] = open ? ["╭─", "─╮"] : ["╰─", "─╯"];
	// More tasks than a narrow terminal has room for must not wrap.
	return truncateToWidth(`${paint(left)} ${line} ${paint(rule)} ${theme.fg("muted", count)} ${paint(right)}`, width, "");
}

// Pi's fullscreen layout is a stack of the transcript and the input dock, and
// Pi has no public way to put a row above it: the bar is added to that stack.
// Nothing is returned for any other layout than this one.
function layoutStack(tui: TUI): VStack | undefined {
	const root = (tui as any).layoutRoot;
	const known = root instanceof VStack && (root as any).entries?.[0]?.component instanceof ScrollView;
	return isViewportTUI(tui) && known ? root : undefined;
}

// Children in one rounded line box: Pi's full rendering of a call, without a
// filled background.
class LineBox implements Component {
	private readonly children: Component[] = [];
	private parts: (readonly string[])[] = [];
	private width = 0;
	private rendered: string[] = [];

	constructor(private readonly paint: (text: string) => string) {}

	addChild(child: Component) {
		this.children.push(child);
	}

	render(width: number): string[] {
		const parts = this.children.map((child) => child.render(Math.max(1, width - 4)));
		// The same array back while the children's lines are the same ones.
		if (width !== this.width || parts.length !== this.parts.length || parts.some((part, i) => part !== this.parts[i])) {
			this.parts = parts;
			this.width = width;
			this.rendered = frame(parts.flat(), width, this.paint);
		}
		return this.rendered;
	}

	invalidate() {
		for (const child of this.children) child.invalidate?.();
	}
}

interface Step {
	toolName: string;
	summary: string;
	isPartial: boolean;
	isError: boolean;
}

function stepsSummary(steps: Step[], open: boolean, theme: Theme): string {
	const parts = [theme.fg("dim", `${open ? "▾" : "▸"} ${steps.length} ${steps.length === 1 ? "step" : "steps"}`)];
	const failed = steps.filter((step) => step.isError).length;
	if (failed) parts.push(theme.fg("error", `${failed} failed`));
	const running = steps.findLast((step) => step.isPartial);
	if (running && !open) {
		parts.push(running.summary);
	} else {
		const counts = new Map<string, number>();
		for (const { toolName } of steps) counts.set(toolName, (counts.get(toolName) ?? 0) + 1);
		parts.push(theme.fg("dim", [...counts].map(([name, count]) => `${count} ${name}`).join(", ")));
	}
	return parts.join(theme.fg("dim", " · "));
}

// Collapsed lines depend on the calls around them, so they are worked out on
// every render; Pi expects the same array back while nothing changed.
class FoldedLines implements Component {
	private rendered: string[] = [];

	constructor(
		private readonly lines: () => string[],
		private readonly pad: number,
		private readonly onClick: (line: number) => boolean,
	) {}

	render(width: number): string[] {
		const lines = this.lines().map(
			(line) => " ".repeat(this.pad) + truncateToWidth(line, Math.max(1, width - 2 * this.pad)),
		);
		if (lines.length !== this.rendered.length || lines.some((line, i) => line !== this.rendered[i])) {
			this.rendered = lines;
		}
		return this.rendered;
	}

	handleMouse(event: TuiMouseEvent) {
		if (event.type !== "click" || event.button !== "left") return undefined;
		return this.onClick(event.y) ? { handled: true } : undefined;
	}

	invalidate() {}
}

const validTasks = (value: unknown): Task[] =>
	Array.isArray(value) ? value.filter((task) => typeof task?.title === "string" && task.status) : [];

export default function (pi: ExtensionAPI) {
	let tasks: Task[] = [];
	let ui: TUI | undefined;

	// The list is shown while Pi works on it. A run that ends with tasks still
	// open (interrupted, or stopped to ask) drops it: the next run sends its own.
	let running = false;
	let ticker: ReturnType<typeof setInterval> | undefined;
	const open = () => running && tasks.some((task) => task.status !== "done");
	pi.on("agent_start", () => {
		running = true;
		clearInterval(ticker);
		// The times on the bar move on by themselves.
		ticker = setInterval(() => open() && ui?.requestRender(), 1000);
	});
	pi.on("agent_settled", () => {
		running = false;
		clearInterval(ticker);
		tasks = [];
		timing = undefined;
		ui?.requestRender();
	});
	pi.on("session_shutdown", () => clearInterval(ticker));

	// " · 3:12 · ~5m left": how long the list has been worked on and how long
	// the rest takes. The model says how many minutes it expects each task to
	// take; once a task is done, those figures only weigh the tasks against
	// each other and the pace comes from the finished ones.
	let timing: { start: number; skipped: number; lastDone: number; done: number } | undefined;
	const weight = (wanted: (task: Task) => boolean) =>
		tasks.filter(wanted).reduce((sum, task) => sum + (task.minutes && task.minutes > 0 ? task.minutes : 1), 0);
	const isDone = (task: Task) => task.status === "done";
	const clock = () => {
		const done = tasks.filter(isDone).length;
		// Tasks that were done before the clock started say nothing about the pace.
		timing ??= { start: Date.now(), skipped: weight(isDone), lastDone: Date.now(), done };
		if (done > timing.done) timing.lastDone = Date.now();
		timing.done = done;
	};
	const times = () => {
		if (!timing) return "";
		const seconds = Math.floor((Date.now() - timing.start) / 1000);
		const elapsed = ` · ${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
		const finished = weight(isDone) - timing.skipped;
		if (finished <= 0 && !tasks.some((task) => task.minutes)) return elapsed;
		const pace = finished > 0 ? (timing.lastDone - timing.start) / finished : 60_000;
		const left = pace * weight((task) => !isDone(task)) - (Date.now() - timing.lastDone);
		return `${elapsed} · ${left < 60_000 ? "<1m" : `~${Math.round(left / 60_000)}m`} left`;
	};

	// The bar renders no line, and so takes no row, while no task is open. It
	// is registered as a widget, which is where it shows (above the editor)
	// when the row at the top is not to be had.
	const taskBarWidget = (tui: TUI, theme: Theme): Component & { dispose(): void } => {
		ui = tui;
		let dropped = false;
		let rendered: string[] = [];
		const bar: Component = {
			render: (width) => {
				let lines: string[] = [];
				if (!open()) {
					dropped = false;
				} else if (!dropped) {
					lines = [taskBar(tasks, width, theme, times())];
				} else {
					const list = tasks.map((task) => taskLine(task, theme));
					lines = [taskBar(tasks, width, theme, times(), true), ...frame(list, width, (text) => theme.fg("border", text)).slice(1)];
				}
				// An empty row sets the bar off from the transcript that scrolls under it.
				if (lines.length > 0 && atTop()) lines.push("");
				if (lines.length !== rendered.length || lines.some((line, i) => line !== rendered[i])) rendered = lines;
				return rendered;
			},
			handleMouse: (event) => {
				if (event.type !== "click" || event.button !== "left") return undefined;
				dropped = !dropped;
				return { handled: true };
			},
			invalidate() {},
		};
		const stack = layoutStack(tui);
		if (stack) {
			stack.children.unshift(bar);
			(stack as any).entries.unshift({ component: bar, shrink: 0 });
		}
		// The stack is not what Pi draws after a switch to the regular mode.
		const atTop = () => stack !== undefined && (tui as any).layoutRoot === stack;
		const none: string[] = [];
		return {
			render: (width) => (atTop() ? none : bar.render(width)),
			handleMouse: (event) => (atTop() ? undefined : bar.handleMouse!(event)),
			invalidate() {},
			dispose: () => stack?.removeChild(bar),
		};
	};

	const showTasks = () => ui?.requestRender();

	// The list lives in the tool results, so it follows /tree and /fork.
	const restoreTasks = (ctx: ExtensionContext) => {
		tasks = [];
		for (const entry of ctx.sessionManager.getBranch()) {
			if (entry.type !== "message" || entry.message.role !== "toolResult") continue;
			if (entry.message.toolName !== "tasks") continue;
			tasks = validTasks((entry.message.details as { tasks?: Task[] } | undefined)?.tasks);
		}
		showTasks();
	};

	// A run is the calls of one task, or the calls between two messages. Its
	// first call draws the summary for all of them.
	const steps = new Map<string, Step>();
	const runs = new Map<string, string[]>();
	let currentRun: string[] | undefined;
	// The steps of a run are listed when Alt+O lists them all, and a click on
	// the summary turns that around for its run.
	let allListed = false;
	const clickedRuns = new Set<string>();
	const listed = (run: string[]) => allListed !== clickedRuns.has(run[0]);

	// Safe to repeat for the same message while it streams in.
	const addToRuns = (message: AgentMessage) => {
		if (message.role === "toolResult" || (message.role === "custom" && !message.display)) return;
		if (message.role !== "assistant") {
			currentRun = undefined;
			return;
		}
		for (const block of message.content) {
			if (block.type === "text" && block.text.trim()) currentRun = undefined;
			if (block.type !== "toolCall") continue;
			const known = runs.get(block.id);
			if (known) {
				currentRun = known;
				continue;
			}
			if (!currentRun || block.name === "tasks") currentRun = [];
			currentRun.push(block.id);
			runs.set(block.id, currentRun);
		}
	};

	// Only the entries Pi shows, so a run never hides behind a compacted call.
	const restoreRuns = (ctx: ExtensionContext) => {
		runs.clear();
		currentRun = undefined;
		for (const entry of ctx.sessionManager.buildContextEntries()) {
			if (entry.type === "message") addToRuns(entry.message);
			else if (entry.type === "compaction" || entry.type === "branch_summary") currentRun = undefined;
			else if (entry.type === "custom_message" && entry.display) currentRun = undefined;
		}
	};

	const toggleRun = (run: string[]) => {
		if (!clickedRuns.delete(run[0])) clickedRuns.add(run[0]);
		return true;
	};
	const summaryOf = (run: string[], ids: string[], theme: Theme) =>
		stepsSummary(ids.flatMap((id) => steps.get(id) ?? []), listed(run), theme);

	// Ctrl+O is Pi's key for every call in full; Alt+O, free in Pi's defaults,
	// is the level between: every summary with its steps.
	pi.registerShortcut("alt+o", {
		description: "List or fold the steps of all tool calls",
		handler: () => {
			allListed = !allListed;
			clickedRuns.clear();
			ui?.requestRender();
		},
	});

	pi.on("message_start", async (event) => addToRuns(event.message));
	pi.on("message_update", async (event) => addToRuns(event.message));
	pi.on("message_end", async (event) => addToRuns(event.message));
	pi.on("session_compact", async (_event, ctx) => restoreRuns(ctx));

	pi.on("session_start", async (_event, ctx) => {
		// An empty label makes hidden thinking take no room at all.
		ctx.ui.setHiddenThinkingLabel("");
		if (ctx.mode === "tui") ctx.ui.setWidget("tasks", taskBarWidget);
		restoreTasks(ctx);
		restoreRuns(ctx);
	});
	pi.on("session_tree", async (_event, ctx) => {
		restoreTasks(ctx);
		restoreRuns(ctx);
	});

	pi.registerTool({
		name: "tasks",
		label: "Tasks",
		description:
			"Replace the task list shown to the user. Send the whole list every time, in the order the work happens, with at most one task active.",
		promptSnippet: "Show the user a short task list for multi-step work and keep it current",
		promptGuidelines: [
			"The user does not see your thinking, only the tasks list. Before work that needs more than a few tool calls, call tasks with three to seven short tasks and mark the first one active.",
			"Call tasks again when you start the next task or the plan changes, in the same message as the first tool call of that task. Mark every task done when you finish.",
			"Give each task your estimate in minutes; the user sees the time left. Correct the estimates of the tasks ahead when you learn more.",
		],
		parameters: Type.Object({
			tasks: Type.Array(
				Type.Object({
					title: Type.String({ description: "A few words, imperative" }),
					status: StringEnum(["pending", "active", "done"] as const),
					minutes: Type.Optional(Type.Number({ description: "How long you expect the task to take you, in minutes" })),
				}),
			),
		}),
		renderShell: "self",

		async execute(_toolCallId, params) {
			tasks = params.tasks;
			clock();
			showTasks();
			return { content: [{ type: "text", text: "Task list updated" }], details: { tasks } };
		},

		// The top bar shows the tasks, so the transcript keeps only the summary of
		// the calls made under this one.
		renderCall(args, theme, context) {
			if (context.expanded) {
				const list = validTasks(args?.tasks);
				return new Text(list.map((task) => taskLine(task, theme)).join("\n"), context.outputPad, 0);
			}
			const run = () => runs.get(context.toolCallId) ?? [];
			return new FoldedLines(
				() => (run().length > 1 ? [`  ${summaryOf(run(), run().slice(1), theme)}`] : []),
				context.outputPad,
				() => toggleRun(run()),
			);
		},

		renderResult(result, _options, theme, context) {
			if (!context.isError) return new Container();
			const text = result.content.map((block) => (block.type === "text" ? block.text : "")).join("\n");
			return new Text(theme.fg("error", text), context.outputPad, 0);
		},
	});

	// What Pi's own renderer returned for a row, kept apart from the collapsed
	// line because the built-in renderers reuse their last component.
	const rows = new WeakMap<object, { call?: Component; result?: Component; box?: LineBox }>();
	const rowOf = (state: object) => rows.get(state) ?? rows.set(state, {}).get(state)!;

	pi.registerToolRenderer((toolName, next) => {
		if (toolName === "tasks") return next();
		const base = next();
		return {
			// Pi's shell is a filled box, so each row frames itself.
			renderShell: "self",

			renderCall(args, theme, context) {
				const row = rowOf(context.state);
				const id = context.toolCallId;
				const summary = toolSummary(toolName, args, theme);
				steps.set(id, { toolName, summary, isPartial: context.isPartial, isError: context.isError });
				if (!context.expanded) {
					const status = context.isError
						? theme.fg("error", " ✗")
						: context.isPartial
							? theme.fg("dim", " …")
							: "";
					const line = `  ${summary}${status}`;
					const run = () => runs.get(id) ?? [id];
					// Outside a task, the first of several calls draws the summary.
					const leads = () => run()[0] === id && run().length > 1;
					return new FoldedLines(
						() => {
							const own = run().length === 1 || listed(run()) ? [line] : [];
							return leads() ? [`  ${summaryOf(run(), run(), theme)}`, ...own] : own;
						},
						context.outputPad,
						(y) => y === 0 && leads() && toggleRun(run()),
					);
				}
				row.call = base?.renderCall
					? base.renderCall(args, theme, { ...context, lastComponent: row.call })
					: new Text(`${theme.fg("toolTitle", theme.bold(toolName))}\n${JSON.stringify(args, null, 2)}`, 0, 0);
				row.box = new LineBox((text) => theme.fg(context.isError ? "error" : "border", text));
				row.box.addChild(row.call);
				return row.box;
			},

			renderResult(result, options, theme, context) {
				const row = rowOf(context.state);
				if (!options.expanded) return new Container();
				row.result = base?.renderResult
					? base.renderResult(result, options, theme, { ...context, lastComponent: row.result })
					: new Text(
							theme.fg("toolOutput", `\n${result.content.map((block) => (block.type === "text" ? block.text : "")).join("\n")}`),
							0,
							0,
						);
				// The call and its result share one box, as in Pi's default shell.
				row.box?.addChild(row.result);
				return new Container();
			},
		};
	});
}
