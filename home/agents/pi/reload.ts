// A `reload` tool: the model does what /reload does, in this and every other
// open Pi session, so a change to Pi's extensions, themes or instructions that
// it made and installed is in effect without the user typing it. The others
// are told through their inbox (`pi-send --reload`, which a rebuild that
// changed these files also runs; inbox.ts passes it on as "reload:request").
// Pi cannot reload while the agent runs and only a command has ctx.reload(),
// so a busy session reloads once its agent has settled.
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

export default function (pi: ExtensionAPI) {
	let ctx: ExtensionContext | undefined;
	let requested = false;

	// Only with expandPromptTemplates is this run as a command, not sent to the model.
	const reload = () => pi.sendUserMessage("/reload-runtime", { expandPromptTemplates: true });

	pi.registerCommand("reload-runtime", {
		description: "Reload extensions, skills, prompts, themes, and context files (what the reload tool runs)",
		handler: async (_args, ctx) => {
			await ctx.reload();
		},
	});

	pi.registerTool({
		name: "reload",
		label: "Reload",
		description:
			"Reload the extensions, skills, prompts, themes and context files of this and every other open Pi session, as /reload does. The conversations are kept. It ends your turn: the reload happens right after it.",
		promptSnippet: "Reload the extensions, themes and instructions of all open Pi sessions",
		promptGuidelines: [
			"After you changed Pi's own extensions, theme or instructions and they are installed (for this config: after the rebuild), write your report and then call reload as the last thing, instead of asking the user to type /reload.",
		],
		parameters: Type.Object({}),

		async execute() {
			requested = true;
			await pi.exec("pi-send", ["--reload"]);
			return { content: [{ type: "text", text: "Pi reloads now." }], details: {}, terminate: true };
		},
	});

	// The bus outlives a reload, the listener must not.
	const unsubscribe = pi.events.on("reload:request", () => {
		if (ctx?.isIdle()) reload();
		else requested = true;
	});

	pi.on("session_start", (_event, context) => {
		ctx = context;
	});

	pi.on("agent_settled", () => {
		if (!requested) return;
		requested = false;
		reload();
	});

	pi.on("session_shutdown", unsubscribe);
}
