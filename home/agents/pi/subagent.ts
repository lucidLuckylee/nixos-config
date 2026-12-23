// Subagents for Pi: a `subagent` tool that hands a side task to a second,
// headless Pi (`pi -p`) on a model picked for the task and returns only its
// final message, so bulk reading and searching stay out of the main context.
// The subagent runs in the same folder with the same tools and instructions,
// on the Claude subscription, keeps no session and cannot start subagents.
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { StringEnum } from "@earendil-works/pi-ai";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

const MODELS = { haiku: "claude-haiku-5-5", sonnet: "claude-sonnet-5-6", opus: "claude-opus-5-6" };

const BRIEF = `You are a subagent: another agent gave you this task and sees nothing but your final message. Work on your own, do not ask questions, and end with a complete report: what you found or did, with file paths and line numbers, and anything that did not work. Do not write to ~/Plans; report what is worth noting instead.`;

export default function (pi: ExtensionAPI) {
	if (process.env.PI_SUBAGENT) return;

	pi.registerTool({
		name: "subagent",
		label: "Subagent",
		description:
			"Give a self-contained task to a subagent and get its final report back. The subagent starts without this conversation: say what to do, where, and what to report. Several calls in one message run side by side.",
		promptSnippet: "Hand an independent side task to a subagent",
		promptGuidelines: [
			"Use subagent for independent read-heavy work: codebase exploration, log and test triage, review. Keep edits in the main thread.",
			"Pick each subagent's model yourself: haiku for file lookups and bulk reads, sonnet for search and discovery that needs judgment, opus for design, review and hard debugging.",
		],
		parameters: Type.Object({
			task: Type.String({ description: "The whole task, with everything the subagent needs to know" }),
			model: StringEnum(["haiku", "sonnet", "opus"] as const),
		}),

		async execute(_toolCallId, params, signal, _onUpdate, ctx) {
			const started = promisify(execFile)(
				"pi",
				["-p", "--no-session", "--model", `claude-code/${MODELS[params.model]}`, "--append-system-prompt", BRIEF, params.task],
				{ cwd: ctx.cwd, env: { ...process.env, PI_SUBAGENT: "1" }, signal, maxBuffer: 16 * 1024 * 1024 },
			);
			// A headless Pi reads its prompt's rest from an open stdin.
			started.child.stdin?.end();
			const run = await started.catch((error) => {
				throw new Error(`subagent: ${String(error.stderr || error.message).trim()}`);
			});
			return { content: [{ type: "text", text: run.stdout.trim() || "(the subagent reported nothing)" }], details: {} };
		},
	});
}
