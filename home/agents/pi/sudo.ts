// Lets sudo ask for approval and the password inside Pi. Commands run without
// a terminal, so sudo falls back to its askpass helper (it needs DISPLAY set
// for that). The helper written here asks this extension over a socket, and
// the extension asks the user. The password is kept in memory, so later sudo
// calls only need the approval.
//
// This guards against sudo calls the user did not expect. It is no defence
// against a hostile process of the same user, which could ask the socket too.
import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer, type Server } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { Input, truncateToWidth } from "@earendil-works/pi-tui";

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

	// Like sudo's own prompt, typing is not echoed.
	const askPassword = (ctx: ExtensionContext) =>
		ctx.ui.custom<string | undefined>((_tui, theme, _keybindings, done) => {
			const input = new Input();
			input.onSubmit = (value) => done(value || undefined);
			input.onEscape = () => done(undefined);
			return {
				handleInput: (data: string) => input.handleInput(data),
				render: (width: number) => [
					truncateToWidth(` ${theme.fg("warning", "Password for sudo")}`, width),
					truncateToWidth(` ${theme.fg("dim", "typing is hidden · enter to confirm · escape to cancel")}`, width),
				],
				invalidate() {},
			};
		});

	// The password for the sudo with this pid, or "" to refuse.
	const answer = async (ctx: ExtensionContext, pid: number): Promise<string> => {
		if (pid === lastPid) {
			// The same sudo asks again only when the password was wrong.
			password = undefined;
		} else {
			let command: string;
			try {
				command = readFileSync(`/proc/${pid}/cmdline`, "utf8").split("\0").slice(1).join(" ").trim();
			} catch {
				return "";
			}
			if (!(await ctx.ui.confirm("Run as root?", `sudo ${command}`))) return "";
		}
		password ??= await askPassword(ctx);
		lastPid = pid;
		return password ?? "";
	};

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
