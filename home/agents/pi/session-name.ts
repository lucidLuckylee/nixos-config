// Names the session after what it is about, in place of its first prompt: a
// small model reads the user's prompts and Pi's replies and picks a few
// words, at the first prompts and again every few as the work moves on. A
// name set by hand with /name is left alone.
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

// Tried on the session's provider; without it the session's own model names.
const SMALL_MODEL = "claude-haiku-5-5";
const RENAME_EVERY = 4;

const clip = (text: string, length: number) => (text.length > length ? `${text.slice(0, length)}…` : text);

// What was said so far: the user's prompts and Pi's replies, without tool
// calls and thinking.
function conversation(ctx: ExtensionContext): { role: "user" | "assistant"; text: string }[] {
	const said: { role: "user" | "assistant"; text: string }[] = [];
	for (const entry of ctx.sessionManager.getBranch()) {
		if (entry.type !== "message") continue;
		const { role, content } = entry.message;
		if (role !== "user" && role !== "assistant") continue;
		const text =
			typeof content === "string"
				? content
				: content.map((block) => (block.type === "text" ? block.text : "")).join(" ");
		if (text.trim()) said.push({ role, text: text.trim() });
	}
	return said;
}

export default function (pi: ExtensionAPI) {
	// The last name given here, and how many prompts the session had then.
	let given: { name: string; prompts: number } | undefined;
	let naming = false;

	const restore = (ctx: ExtensionContext) => {
		given = undefined;
		for (const entry of ctx.sessionManager.getBranch()) {
			if (entry.type === "custom" && entry.customType === "session-name") {
				given = entry.data as { name: string; prompts: number };
			}
		}
	};
	pi.on("session_tree", async (_event, ctx) => restore(ctx));

	const rename = async (ctx: ExtensionContext, said: ReturnType<typeof conversation>) => {
		const current = ctx.model;
		if (!current) return;
		const small = ctx.modelRegistry.find(current.provider, SMALL_MODEL);
		const model = small && ctx.modelRegistry.hasConfiguredAuth(small) ? small : current;

		// The start says what the session set out to do, the end where it is
		// now; a long session's middle is left out. A reply opens with its
		// outcome, so the start of each is enough.
		const lines = said.map(({ role, text }) => `${role === "user" ? "User" : "Pi"}: ${clip(text.replace(/\s+/g, " "), 300)}`);
		const shown = lines.length > 40 ? [...lines.slice(0, 6), "…", ...lines.slice(-32)] : lines;
		// streamSimple without a reasoning level turns thinking off, which would
		// otherwise use up the few tokens before any name is written.
		const stream = ctx.modelRegistry.streamSimple(
			model,
			{
				systemPrompt:
					"You name coding-agent sessions so their user can tell them apart in a list. Reply with the name only: two to five words, no quotes, no full stop, sentence case. Name what the session as a whole is about, not the latest request; greetings and one-word prompts say nothing about it.",
				messages: [
					{
						role: "user",
						content: [
							{
								type: "text",
								text: [
									given ? `Current name: ${given.name}\nKeep it if it still fits.\n` : "",
									"The conversation so far, oldest first:",
									...shown,
								].join("\n"),
							},
						],
						timestamp: Date.now(),
					},
				],
			},
			{ maxTokens: 40, cacheRetention: "none" },
		);
		const response = await stream.result();
		// A failed request comes back as a message, not as an exception.
		if (response.stopReason === "error") throw new Error(response.errorMessage);
		const text = response.content.map((block) => (block.type === "text" ? block.text : "")).join("");
		const name = clip(text.trim().split("\n")[0].replace(/^["'`]+|["'`.]+$/g, ""), 40);
		if (!name) return;

		pi.appendUsage({ kind: "session-name", provider: response.provider, model: response.model, usage: response.usage });
		given = { name, prompts: said.filter(({ role }) => role === "user").length };
		pi.appendEntry("session-name", given);
		if (name !== pi.getSessionName()) pi.setSessionName(name);
	};

	const consider = (ctx: ExtensionContext, said: ReturnType<typeof conversation>) => {
		const prompts = said.filter(({ role }) => role === "user");
		// A name that is not the one given here was set by the user.
		const name = pi.getSessionName();
		if (ctx.mode !== "tui" || (name && name !== given?.name)) return;
		// Early prompts say most about a session, so the name is looked at again
		// at the second and the fourth, and after that every few.
		const due = !given ? 1 : given.prompts < RENAME_EVERY ? given.prompts * 2 : given.prompts + RENAME_EVERY;
		if (naming || prompts.length < due) return;
		// Not awaited: nothing waits for the name, and after a failed call the
		// next prompt tries again.
		naming = true;
		void rename(ctx, said)
			.catch((error) => ctx.ui.notify(`Session name: ${error instanceof Error ? error.message : error}`, "warning"))
			.finally(() => {
				naming = false;
			});
	};

	// A session opened without a name gets one right away.
	pi.on("session_start", async (_event, ctx) => {
		restore(ctx);
		consider(ctx, conversation(ctx));
	});

	pi.on("before_agent_start", async (event, ctx) => {
		if (event.messageType !== "user" || !event.prompt?.trim()) return;
		// The prompt that starts this run may not be in the session yet.
		const said = conversation(ctx);
		const last = said.findLast(({ role }) => role === "user");
		if (last?.text !== event.prompt.trim()) said.push({ role: "user", text: event.prompt.trim() });
		consider(ctx, said);
	});
}
