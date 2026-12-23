// Reads Pi's answer out loud: /speak turns it on or off for this session, and
// then the text of the last message of a run is spoken once the agent has
// settled (`pi-speak`, Piper on this machine). Any key stops it, as does the
// next prompt; holding Space to dictate is a key, so the microphone does not
// hear it. Whether it is on, and what is speaking, is kept in files by Pi's
// pid, so both survive a reload.
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { isKeyRelease } from "@earendil-works/pi-tui";

// What is said of a Markdown answer: no code blocks, no markup.
const spoken = (text: string) =>
	text
		.replace(/```[\s\S]*?(```|$)/g, " ")
		.replace(/\[([^\]]*)\]\([^)]*\)/g, "$1")
		.replace(/^\s*(#+|[-*]|\d+\.)\s+/gm, "")
		.replace(/[*_`|]/g, "")
		.trim();

export default function (pi: ExtensionAPI) {
	const dir = join(process.env.XDG_RUNTIME_DIR ?? tmpdir(), "pi-speak");
	const on = join(dir, `${process.pid}.on`);
	const speaking = join(dir, `${process.pid}.speaking`);
	let answer = "";
	let unsubscribe: (() => void) | undefined;

	const stop = () => {
		if (!existsSync(speaking)) return;
		try {
			// The whole group: piper and the player.
			process.kill(-Number(readFileSync(speaking, "utf8")), "SIGTERM");
		} catch {}
		rmSync(speaking, { force: true });
	};

	const say = (text: string) => {
		stop();
		const child = spawn("pi-speak", { detached: true, stdio: ["pipe", "ignore", "ignore"] });
		child.on("error", () => {});
		if (!child.pid) return;
		mkdirSync(dir, { recursive: true, mode: 0o700 });
		writeFileSync(speaking, String(child.pid));
		child.on("exit", () => {
			if (existsSync(speaking) && readFileSync(speaking, "utf8") === String(child.pid)) rmSync(speaking, { force: true });
		});
		child.stdin!.on("error", () => {});
		child.stdin!.end(text);
		child.unref();
	};

	pi.registerCommand("speak", {
		description: "Read answers out loud in this session, or stop doing so",
		handler: async (_args, ctx) => {
			if (existsSync(on)) {
				rmSync(on);
				stop();
				ctx.ui.notify("Answers are no longer read out loud.", "info");
			} else {
				mkdirSync(dir, { recursive: true, mode: 0o700 });
				writeFileSync(on, "");
				ctx.ui.notify("Answers are read out loud from now on; any key stops one.", "info");
			}
		},
	});

	pi.on("session_start", (_event, ctx) => {
		if (ctx.mode !== "tui") return;
		unsubscribe?.();
		unsubscribe = ctx.ui.onTerminalInput((data) => {
			// Key presses only: no mouse, no focus reports, no releases.
			if (!data.startsWith("\x1b[<") && data !== "\x1b[I" && data !== "\x1b[O" && !isKeyRelease(data)) stop();
			return undefined;
		});
	});

	pi.on("before_agent_start", stop);

	pi.on("agent_end", (event) => {
		answer = "";
		for (const message of event.messages) {
			if (message.role !== "assistant" || !Array.isArray(message.content)) continue;
			const text = message.content.map((part) => (part.type === "text" ? part.text : "")).join("\n");
			if (text.trim()) answer = text;
		}
	});

	pi.on("agent_settled", (event) => {
		const text = spoken(answer);
		answer = "";
		if (!event.aborted && text && existsSync(on)) say(text);
	});

	pi.on("session_shutdown", (event) => {
		unsubscribe?.();
		unsubscribe = undefined;
		// A reload right after the answer (the reload tool) lets it finish.
		if (event.reason === "reload") return;
		stop();
		rmSync(on, { force: true });
	});
}
