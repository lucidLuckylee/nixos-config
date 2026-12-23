// Lets sudo ask for approval and the password inside Pi. Commands run without
// a terminal, so sudo falls back to its askpass helper (it needs DISPLAY set
// for that). The helper written here asks this extension over a socket, and
// the extension asks the user, in a box that shows the whole command with the
// sudo call standing out. A command longer than half the screen is scrolled
// to that call, and the arrow keys, the page keys and the wheel move through it. The password is kept in memory, so later sudo calls
// only need the approval.
//
// This guards against sudo calls the user did not expect. It is no defence
// against a hostile process of the same user, which could ask the socket too.
import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer, type Server } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { Input, matchesKey, truncateToWidth, visibleWidth, wrapTextWithAnsi } from "@earendil-works/pi-tui";

const argvOf = (pid: number) => readFileSync(`/proc/${pid}/cmdline`, "utf8").split("\0").slice(0, -1);
const parentOf = (pid: number) => {
	const stat = readFileSync(`/proc/${pid}/stat`, "utf8");
	return Number(stat.slice(stat.lastIndexOf(")") + 2).split(" ")[1]);
};

// The whole command Pi was asked to run. The shell Pi started for it is the
// ancestor of sudo whose parent is Pi, and its last argument is the text. But
// bash runs the last part of a command in place of itself, and then the text
// is gone from /proc: in that case the command is the one of those Pi is
// running (`known`) that has this sudo call, or the only one there is.
function shellCommand(pid: number, sudo: string, target: string | undefined, known: string[]): string {
	let shell = pid;
	for (let depth = 0; parentOf(shell) !== process.pid; depth++) {
		shell = parentOf(shell);
		if (shell <= 1 || depth > 32) return sudo;
	}
	const argv = argvOf(shell);
	if (shell !== pid && argv.includes("-c")) return argv.at(-1)!;
	const calling = known.filter((command) =>
		sudoSpans(command).some(([start, end]) => !target || command.slice(start, end).includes(target)),
	);
	return calling.length === 1 ? calling[0] : known.length === 1 ? known[0] : sudo;
}

// Where sudo calls stand in a shell command: from the word `sudo` to the next
// operator outside quotes.
function sudoSpans(command: string): [number, number][] {
	const spans: [number, number][] = [];
	let quote = "";
	let start = -1;
	for (let i = 0; i <= command.length; i++) {
		const char = command[i];
		if (quote) {
			if (char === quote) quote = "";
			else if (char === "\\" && quote === '"') i++;
			if (char !== undefined) continue;
		}
		if (char === "'" || char === '"') quote = char;
		else if (char === "\\") i++;
		const redirect = command[i - 1] === ">" || command[i + 1] === ">";
		if (start >= 0 && (char === undefined || "|;\n)".includes(char) || (char === "&" && !redirect))) {
			spans.push([start, command.slice(0, i).trimEnd().length]);
			start = -1;
		}
		const wordStart = i === 0 || /[\s|;&(`]/.test(command[i - 1]);
		if (start < 0 && !quote && wordStart && /^sudo(\s|$)/.test(command.slice(i, i + 5))) start = i;
	}
	return spans;
}

export default function (pi: ExtensionAPI) {
	const dir = join(process.env.XDG_RUNTIME_DIR ?? tmpdir(), `pi-sudo-${process.pid}`);
	const socketPath = join(dir, "socket");
	const askpass = join(dir, "askpass");
	// Sends the pid of the sudo that started it and prints the reply for sudo.
	const helper = `#!${process.execPath}
const socket = require("node:net").connect(${JSON.stringify(socketPath)});
let reply = "";
socket.on("data", (chunk) => (reply += chunk));
socket.on("end", () => (reply ? console.log(reply) : process.exit(1)));
socket.on("error", () => process.exit(1));
socket.end(String(process.ppid));
`;

	let server: Server | undefined;
	let password: string | undefined;
	let lastPid: number | undefined;
	let queue: Promise<unknown> = Promise.resolve();
	// The bash commands Pi is running, by tool call, and the last `!` command.
	const running = new Map<string, string>();
	let userCommand = "";

	// One box for the approval and, when sudo has not been given the password
	// yet, for typing it. Resolves to the password, or to nothing when refused.
	const prompt = (ctx: ExtensionContext, pid: number, sudo: string, wrong: boolean) =>
		ctx.ui.custom<string | undefined>(
			(tui, theme, keybindings, done) => {
				// The whole command is shown, with this sudo call standing out.
				const target = argvOf(pid).slice(1).find((arg) => !arg.startsWith("-"));
				const known = [...running.values(), userCommand].filter(Boolean);
				const command = shellCommand(pid, sudo, target, known).replaceAll("\t", "  ");
				const spans = sudoSpans(command);
				const span = spans.find(([start, end]) => target && command.slice(start, end).includes(target)) ?? spans[0];
				const dim = (text: string) => theme.fg("dim", text);
				const bright = (text: string) => theme.fg("toolTitle", theme.bold(text));
				const body = span
					? dim(command.slice(0, span[0])) + bright(command.slice(span[0], span[1])) + dim(command.slice(span[1]))
					: // sudo is called from inside something the command runs.
						`${dim(command)}\n\n${dim("runs")} ${bright(sudo)}`;

				let typing = wrong;
				// The first line shown of a command that does not fit; set at the first render.
				let top: number | undefined;
				let page = 1;
				let allow = true;
				const input = new Input();
				input.onSubmit = (value) => done(value || undefined);
				input.onEscape = () => done(undefined);
				const choose = () => {
					if (!allow) done(undefined);
					else if (password !== undefined) done(password);
					else typing = true;
				};
				const option = (label: string, selected: boolean) =>
					selected
						? theme.fg("accent", `\ue0ba${theme.inverse(theme.bold(` ${label} `))}\ue0bc`)
						: theme.fg("muted", `  ${label}  `);

				return {
					// Else the page keys scroll the transcript behind the box.
					capturesViewportInput: true,
					handleMouse(event: { type: string; wheelDelta?: number }) {
						if (event.type !== "wheel" || top === undefined) return undefined;
						top += event.wheelDelta ?? 0;
						return { handled: true };
					},
					handleInput(data: string) {
						const scroll = { up: -1, down: 1, pageUp: -page, pageDown: page };
						const by = Object.entries(scroll).find(([key]) => matchesKey(data, key))?.[1];
						if (by && top !== undefined) top += by;
						else if (typing) input.handleInput(data);
						else if (keybindings.matches(data, "tui.select.cancel") || data === "n") done(undefined);
						else if (keybindings.matches(data, "tui.select.confirm")) choose();
						else if (data === "y") {
							allow = true;
							choose();
						} else if (["left", "right", "tab"].some((key) => matchesKey(data, key))) allow = !allow;
						tui.requestRender();
					},
					render(width: number) {
						const inner = Math.max(1, width - 4);
						const edge = (text: string) => theme.fg("warning", text);
						const title = ` ${theme.fg("warning", theme.bold("Run as root?"))} `;
						const controls = typing
							? `${wrong ? `${theme.fg("error", "Wrong password.")} ` : ""}${theme.fg("warning", "Password")} ${dim("· typing is hidden · enter to confirm · esc to cancel")}`
							: `${option("Allow", allow)} ${option("Deny", !allow)}  ${dim("enter to choose · esc to deny")}`;
						const row = (line: string) =>
							`${edge("│")} ${line}${" ".repeat(Math.max(0, inner - visibleWidth(line)))} ${edge("│")}`;
						let shown = wrapTextWithAnsi(body, inner);
						page = Math.max(3, Math.floor((process.stdout.rows ?? 40) / 2) - 2);
						if (shown.length > page + 2) {
							const last = shown.length - page;
							// Starts a line above the sudo call.
							top ??= span ? wrapTextWithAnsi(command.slice(0, span[0]) || " ", inner).length - 2 : last;
							top = Math.max(0, Math.min(last, top));
							const more = (arrow: string, lines: number) =>
								lines ? dim(`${arrow} ${lines} more ${lines === 1 ? "line" : "lines"} · ↑↓ page keys or wheel to scroll`) : "";
							shown = [more("↑", top), ...shown.slice(top, top + page), more("↓", last - top)];
						} else top = undefined;
						return [
							edge("╭─") + title + edge(`${"─".repeat(Math.max(0, width - 3 - visibleWidth(title)))}╮`),
							...shown.map(row),
							row(""),
							row(truncateToWidth(controls, inner)),
							edge(`╰${"─".repeat(Math.max(0, width - 2))}╯`),
						];
					},
					invalidate() {},
				};
			},
			{ blocked: { kind: "permission", message: "Run as root?" } },
		);

	// The password for the sudo with this pid, or "" to refuse.
	const answer = async (ctx: ExtensionContext, pid: number): Promise<string> => {
		let sudo: string;
		try {
			sudo = ["sudo", ...argvOf(pid).slice(1)].join(" ");
		} catch {
			return "";
		}
		// The same sudo asks again only when the password was wrong.
		const wrong = pid === lastPid;
		if (wrong) password = undefined;
		const given = await prompt(ctx, pid, sudo, wrong);
		if (given === undefined) return "";
		password = given;
		lastPid = pid;
		return password;
	};

	pi.on("tool_execution_start", (event) => {
		if (event.toolName === "bash" && typeof event.args?.command === "string") {
			running.set(event.toolCallId, event.args.command);
		}
	});
	pi.on("tool_execution_end", (event) => {
		running.delete(event.toolCallId);
	});
	pi.on("user_bash", (event) => {
		userCommand = event.command;
	});

	pi.on("session_start", (_event, ctx) => {
		if (ctx.mode !== "tui") return;
		rmSync(dir, { recursive: true, force: true });
		mkdirSync(dir, { mode: 0o700 });
		writeFileSync(askpass, helper, { mode: 0o700 });
		server = createServer({ allowHalfOpen: true }, (socket) => {
			let request = "";
			socket.on("data", (chunk) => (request += chunk));
			socket.on("error", () => {});
			socket.on("end", () => {
				// One dialog at a time when several sudo calls run in parallel.
				queue = queue
					.then(async () => socket.end(await answer(ctx, Number(request))))
					.catch(() => socket.destroy());
			});
		});
		server.listen(socketPath);
		process.env.SUDO_ASKPASS = askpass;
	});

	pi.on("session_shutdown", () => {
		server?.close();
		server = undefined;
		rmSync(dir, { recursive: true, force: true });
	});
}
