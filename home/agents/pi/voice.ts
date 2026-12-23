// Hold Space in the editor to dictate: the first key repeat starts
// `pi-send --dictate`, which records and transcribes on this machine and says
// how far it got; that is written into the editor where the cursor was, again
// with every pass. Escape takes it out again. It needs the terminal to report
// key releases (Kitty keyboard protocol), so it does nothing in tmux.
import { type ChildProcess, spawn } from "node:child_process";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { isKeyRelease, isKittyProtocolActive, matchesKey } from "@earendil-works/pi-tui";

export default function (pi: ExtensionAPI) {
	let ctx: ExtensionContext;
	let unsubscribe: (() => void) | undefined;
	// The dictation, until its last words are in the editor, and whether Space is still down for it.
	let dictation: ChildProcess | undefined;
	let recording = false;
	let dropped = false;
	// When Space last went down or repeated, and the editor's text before the press.
	let spaceAt = 0;
	let textBefore = "";

	// The editor's text is all an extension gets, so the cursor is found as the
	// place where the press put its space, and it ends up behind the text.
	const start = () => {
		const typed = ctx.ui.getEditorText();
		let cursor = 0;
		while (cursor < textBefore.length && textBefore[cursor] === typed[cursor]) cursor++;
		const before = textBefore.slice(0, cursor);
		const head = before === "" || /\s$/.test(before) ? before : `${before} `;
		const tail = textBefore.slice(cursor);
		const child = spawn("pi-send", ["--dictate"], { stdio: ["ignore", "pipe", "pipe"] });
		dictation = child;
		recording = true;
		dropped = false;
		let unread = "";
		let errors = "";
		// How loud it is now, as 24 dots that fill from the left and go from green
		// to red: none at the quietest it has been (the room and the microphone's
		// noise, which depend on its gain), all at -6 dB (RMS), where it clips.
		let floor = -20;
		let heardLevels = 0;
		const meter = (level: number) => {
			const db = 20 * Math.log10(Math.max(level, 1e-4));
			// The first half second is the microphone settling.
			// Not below -50 dB: the noise-cancelling microphone is silent between words.
			if (++heardLevels > 5) floor = Math.min(floor, Math.max(db, -50));
			const filled = heardLevels > 5 ? Math.round(Math.max(0, Math.min(1, (db - floor - 3) / (-6 - floor - 3))) * 24) : 0;
			const dot = (i: number) => {
				const red = Math.round(Math.min(1, i / 11.5) * 230);
				const green = Math.round(Math.min(1, (23 - i) / 11.5) * 200);
				return i < filled ? `\x1b[38;2;${red};${green};40m●` : "\x1b[38;2;70;78;84m●";
			};
			return `${Array.from({ length: 24 }, (_, i) => dot(i)).join("")}\x1b[39m`;
		};
		let levels = meter(0);
		ctx.ui.setEditorText(head + tail);
		ctx.ui.setStatus("voice", `● listening ${levels} release Space to stop`);
		child.stdout!.on("data", (chunk) => {
			unread += chunk;
			const lines = unread.split("\n");
			unread = lines.pop()!;
			// A line is what was heard so far, or a tab and how loud it is now (RMS, 0..1).
			const heard = lines.filter((line) => !line.startsWith("\t")).pop();
			if (heard && dictation === child) ctx.ui.setEditorText(head + heard + tail);
			for (const line of lines) if (line.startsWith("\t")) levels = meter(Number(line));
			if (recording && dictation === child) ctx.ui.setStatus("voice", `● listening ${levels} release Space to stop`);
		});
		child.stderr!.on("data", (chunk) => (errors += chunk));
		child.on("error", (error) => (errors = error.message));
		child.on("close", (code) => {
			if (dictation !== child) return;
			dictation = undefined;
			recording = false;
			ctx.ui.setStatus("voice", undefined);
			if (dropped) ctx.ui.setEditorText(head + tail);
			else if (code !== 0) ctx.ui.notify(`voice: ${errors.trim().split("\n").pop() || `pi-send exited with ${code}`}`, "warning");
		});
	};

	const stop = (keep: boolean) => {
		if (!dictation || (keep && !recording)) return;
		recording = false;
		dropped = !keep;
		if (keep) ctx.ui.setStatus("voice", "transcribing…");
		dictation.kill(keep ? "SIGINT" : "SIGTERM");
	};

	const onInput = (data: string) => {
		if (!isKittyProtocolActive()) return undefined;
		const space = data === " " || matchesKey(data, "space");
		if (space && isKeyRelease(data)) {
			spaceAt = 0;
			stop(true);
			return { consume: true };
		}
		// A release that never arrived (the window lost focus) must not make the
		// next press look like a repeat; repeats come much faster than this.
		const held = space && Date.now() - spaceAt < 1000;
		if (space) spaceAt = Date.now();
		if (dictation) {
			// Keys would be overwritten by the next pass; the mouse still scrolls.
			if (data.startsWith("\x1b[<")) return undefined;
			if (matchesKey(data, "escape") && !isKeyRelease(data)) stop(false);
			else if (space && !held) stop(true);
			return { consume: true };
		}
		if (!space) return undefined;
		if (!held) {
			textBefore = ctx.ui.getEditorText();
			return undefined;
		}
		// Only when the press went into the editor, not into a dialog.
		if (ctx.ui.getEditorText().length !== textBefore.length + 1) return undefined;
		start();
		return { consume: true };
	};

	pi.on("session_start", (_event, context) => {
		ctx = context;
		if (ctx.mode !== "tui") return;
		unsubscribe?.();
		unsubscribe = ctx.ui.onTerminalInput(onInput);
	});

	pi.on("session_shutdown", () => {
		stop(false);
		dictation = undefined;
		unsubscribe?.();
		unsubscribe = undefined;
	});
}
