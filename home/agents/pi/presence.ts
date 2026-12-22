// Tells the desktop bar what this session is doing: one file per Pi process
// in $XDG_RUNTIME_DIR/pi-sessions, rewritten whenever the state changes and
// removed when the session ends. The bar lists the files and a click there
// focuses the session's terminal window (home/quickshell/Agents.qml).
import { existsSync, mkdirSync, readdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

type Node = { pid?: number; nodes: Node[]; floating_nodes: Node[] };

const parentOf = (pid: number) => {
	const stat = readFileSync(`/proc/${pid}/stat`, "utf8");
	return Number(stat.slice(stat.lastIndexOf(")") + 2).split(" ")[1]);
};

export default function (pi: ExtensionAPI) {
	const dir = join(process.env.XDG_RUNTIME_DIR ?? tmpdir(), "pi-sessions");
	const file = join(dir, `${process.pid}.json`);

	// Set while the session is published.
	let cwd: string | undefined;
	let window: number | undefined;
	let run: "idle" | "working" | "done" | "error" = "idle";
	let prompting = false;
	let failed = false;
	let shown = { state: "", since: 0 };

	const publish = () => {
		if (!cwd) return;
		// A dialog only holds the session up while a run waits for its answer.
		const state = prompting && run === "working" ? "waiting" : run;
		if (state !== shown.state) shown = { state, since: Date.now() };
		const session = { pid: process.pid, name: pi.getSessionName() || basename(cwd), cwd, ...shown, window };
		// The bar must never read half a file.
		writeFileSync(`${file}.tmp`, JSON.stringify(session));
		renameSync(`${file}.tmp`, file);
	};

	// The pid of the terminal window: the nearest ancestor that owns a window
	// in Sway. Nothing when there is none, as in tmux or over ssh.
	const findWindow = async () => {
		const tree = await pi.exec("swaymsg", ["-t", "get_tree"], { timeout: 5000 });
		const owners = new Set<number>();
		const visit = (node: Node) => {
			if (node.pid) owners.add(node.pid);
			for (const child of [...node.nodes, ...node.floating_nodes]) visit(child);
		};
		visit(JSON.parse(tree.stdout));
		for (let pid = process.pid; pid > 1; pid = parentOf(pid)) {
			if (owners.has(pid)) return pid;
		}
	};

	pi.on("session_start", (_event, ctx) => {
		if (ctx.mode !== "tui") return;
		mkdirSync(dir, { recursive: true, mode: 0o700 });
		// A killed Pi leaves its file behind.
		for (const name of readdirSync(dir)) {
			if (!existsSync(`/proc/${Number.parseInt(name, 10)}`)) rmSync(join(dir, name), { force: true });
		}
		cwd = ctx.cwd;
		publish();
		// Not awaited: the session shows up at once and gets its window after.
		void findWindow()
			.then((pid) => {
				window = pid;
				publish();
			})
			.catch(() => {});
	});

	pi.on("agent_start", () => {
		run = "working";
		publish();
	});
	// A run can end several times before it settles: Pi retries failed
	// requests, and only the last ending says how the run went.
	pi.on("agent_end", (event) => {
		const last = event.messages.at(-1);
		failed = last?.role === "assistant" && last.stopReason === "error";
	});
	pi.on("agent_settled", () => {
		run = failed ? "error" : "done";
		publish();
	});

	pi.on("ui_prompt_start", () => {
		prompting = true;
		publish();
	});
	pi.on("ui_prompt_end", () => {
		prompting = false;
		publish();
	});

	pi.on("session_info_changed", () => publish());

	pi.on("session_shutdown", () => {
		cwd = undefined;
		rmSync(file, { force: true });
	});
}
