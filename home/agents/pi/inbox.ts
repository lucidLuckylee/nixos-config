// Prompts from outside the terminal: each interactive session listens on
// $XDG_RUNTIME_DIR/pi-inbox/<pid>.sock for JSON lines. `{"text": …}` is sent
// as if it was typed (a running session is steered by it), `{"status": …}`
// shows a note below the editor until an empty one clears it, `{"reload":
// true}` reloads the session (reload.ts). The bar's Pi
// menu writes what is typed there (quickshell/Agents.qml), and pi-send
// (pi-send.py) what is typed or spoken elsewhere; without a session named,
// pi-send picks the socket touched last, and a session touches its own with
// every prompt.
import { mkdirSync, readdirSync, rmSync, utimesSync } from "node:fs";
import { createServer, type Server } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
	const dir = join(process.env.XDG_RUNTIME_DIR ?? tmpdir(), "pi-inbox");
	const path = join(dir, `${process.pid}.sock`);
	let server: Server | undefined;
	let ctx: ExtensionContext;

	pi.on("session_start", (_event, context) => {
		ctx = context;
		if (ctx.mode !== "tui" || server) return;
		mkdirSync(dir, { recursive: true, mode: 0o700 });
		// A killed Pi leaves its socket behind.
		for (const name of readdirSync(dir)) {
			const pid = Number.parseInt(name, 10);
			if (pid === process.pid || !readdirSync("/proc").includes(String(pid))) rmSync(join(dir, name), { force: true });
		}
		server = createServer((connection) => {
			let unread = "";
			connection.on("error", () => {});
			connection.on("data", (chunk) => {
				unread += chunk;
				const lines = unread.split("\n");
				unread = lines.pop()!;
				for (const line of lines) receive(line);
			});
		}).listen(path);
	});

	const receive = (line: string) => {
		try {
			const message = JSON.parse(line);
			if (typeof message.status === "string") ctx.ui.setStatus("inbox", message.status || undefined);
			if (message.reload === true) pi.events.emit("reload:request", undefined);
			if (typeof message.text === "string" && message.text.trim()) {
				pi.sendUserMessage(message.text.trim(), ctx.isIdle() ? undefined : { deliverAs: "steer" });
			}
		} catch (error) {
			ctx.ui.notify(`inbox: ${error instanceof Error ? error.message : error}`, "warning");
		}
	};

	pi.on("before_agent_start", (event) => {
		if (event.messageType === "user" && server) utimesSync(path, new Date(), new Date());
	});

	pi.on("session_shutdown", () => {
		server?.close();
		server = undefined;
		rmSync(path, { force: true });
	});
}
