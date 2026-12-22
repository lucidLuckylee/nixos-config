// Web search for Pi. Pi cannot read the Anthropic API's own search tool in a
// model's reply, so this tool asks a small model in a request of its own, with
// that search tool switched on, and hands back what it found and the sources.
// It runs on the session's Anthropic key; a search costs about a cent on top
// of the small model's tokens.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

const MODEL = "claude-haiku-5-5";
const SEARCH_FEE = 0.01;

const BRIEF = `You search the web for a coding agent. Search, then report what you found: the facts that answer the question, with exact names, versions and dates, each followed by the URL it came from. Be complete, do not pad, and do not answer from memory. If the results do not answer the question, say so.`;

export default function (pi: ExtensionAPI) {
	pi.registerTool({
		name: "web_search",
		label: "Web search",
		description:
			"Search the web. Returns what the search found, with the source URLs. Ask one focused question per call and include the names, versions and dates that matter.",
		promptSnippet: "Search the web for current information",
		promptGuidelines: [
			"Use web_search for facts that may have changed since your training or that you are not sure of, and name the URLs it returns. Fetch a result's page when the summary is not enough.",
		],
		parameters: Type.Object({
			query: Type.String({ description: "What to find out, as a question or as search terms" }),
		}),

		async execute(_toolCallId, params, signal, _onUpdate, ctx) {
			const key = await ctx.modelRegistry.getApiKeyForProvider("anthropic");
			if (!key) throw new Error("web_search needs an Anthropic API key");

			const messages: { role: string; content: unknown }[] = [{ role: "user", content: params.query }];
			const usage = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, searches: 0 };
			const answer: string[] = [];
			const sources = new Map<string, string>();

			// A long search can stop with `pause_turn`; sending the reply back continues it.
			for (let round = 0; round < 4; round++) {
				const response = await fetch("https://api.anthropic.com/v1/messages", {
					method: "POST",
					signal,
					headers: { "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json" },
					body: JSON.stringify({
						model: MODEL,
						max_tokens: 4000,
						system: BRIEF,
						messages,
						tools: [{ type: "web_search_20250305", name: "web_search", max_uses: 5 }],
					}),
				});
				const reply = await response.json();
				if (!response.ok) throw new Error(`web_search: ${reply.error?.message ?? response.statusText}`);

				usage.input += reply.usage.input_tokens;
				usage.output += reply.usage.output_tokens;
				usage.cacheRead += reply.usage.cache_read_input_tokens ?? 0;
				usage.cacheWrite += reply.usage.cache_creation_input_tokens ?? 0;
				usage.searches += reply.usage.server_tool_use?.web_search_requests ?? 0;
				for (const block of reply.content) {
					if (block.type !== "text") continue;
					answer.push(block.text);
					for (const cited of block.citations ?? []) if (cited.url) sources.set(cited.url, cited.title ?? "");
				}
				if (reply.stop_reason !== "pause_turn") break;
				messages.push({ role: "assistant", content: reply.content });
			}

			const rates = ctx.modelRegistry.find("anthropic", MODEL)?.cost ?? { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 };
			const cost = {
				input: (usage.input * rates.input) / 1e6 + usage.searches * SEARCH_FEE,
				output: (usage.output * rates.output) / 1e6,
				cacheRead: (usage.cacheRead * rates.cacheRead) / 1e6,
				cacheWrite: (usage.cacheWrite * rates.cacheWrite) / 1e6,
			};
			const list = [...sources].map(([url, title]) => `- ${title ? `${title}: ` : ""}${url}`);
			return {
				content: [{ type: "text", text: `${answer.join("").trim()}${list.length ? `\n\nSources:\n${list.join("\n")}` : ""}` }],
				details: { searches: usage.searches, sources: list.length },
				usage: {
					input: usage.input,
					output: usage.output,
					cacheRead: usage.cacheRead,
					cacheWrite: usage.cacheWrite,
					totalTokens: usage.input + usage.output + usage.cacheRead + usage.cacheWrite,
					cost: { ...cost, total: cost.input + cost.output + cost.cacheRead + cost.cacheWrite },
				},
			};
		},
	});
}
