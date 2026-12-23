// Web search for Pi. Pi cannot read the Anthropic API's own search tool in a
// model's reply, so this tool asks a small model in a Claude Code run of its
// own, with nothing but Claude Code's search tool, and hands back what it
// found and the sources. Like the claude-code provider it runs on the Claude
// subscription, not on an API key.
import { execFile } from "node:child_process";
import { tmpdir } from "node:os";
import { promisify } from "node:util";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

const MODEL = "claude-haiku-5-5";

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

		async execute(_toolCallId, params, signal) {
			// No settings, MCP servers, skills or CLAUDE.md (hence the folder): only
			// the search tool. With an API key in its environment Claude Code would
			// bill that instead of the subscription.
			const { ANTHROPIC_API_KEY: _key, ...env } = process.env;
			const run = await promisify(execFile)(
				"claude",
				[
					"-p", params.query,
					"--model", MODEL,
					"--system-prompt", BRIEF,
					"--tools", "WebSearch",
					"--allowedTools", "WebSearch",
					"--setting-sources", "",
					"--strict-mcp-config",
					"--disable-slash-commands",
					"--no-session-persistence",
					"--output-format", "json",
				],
				{ cwd: tmpdir(), env, signal, maxBuffer: 16 * 1024 * 1024 },
			).catch((error) => {
				// Claude Code reports a failed run on stdout too, with a non-zero exit.
				if (typeof error.stdout === "string" && error.stdout.trim()) return { stdout: error.stdout as string };
				throw error;
			});
			const reply = JSON.parse(run.stdout);
			if (reply.is_error) throw new Error(`web_search: ${reply.result}`);
			const searches = Object.values<any>(reply.modelUsage ?? {}).reduce((sum, used) => sum + (used.webSearchRequests ?? 0), 0);
			return { content: [{ type: "text", text: String(reply.result).trim() }], details: { searches } };
		},
	});
}
