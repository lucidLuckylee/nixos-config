// A `choose` tool: instead of ending with a list of things that could be done
// next, the model offers them here and the user ticks the ones to go ahead
// with. The list is a box in the editor's place: up and down move, space
// ticks, `a` ticks all or none, enter confirms and escape dismisses it.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { matchesKey, truncateToWidth, visibleWidth, wrapTextWithAnsi } from "@earendil-works/pi-tui";
import { Type } from "typebox";

export default function (pi: ExtensionAPI) {
	pi.registerTool({
		name: "choose",
		label: "Choose",
		description:
			"Offer the user a list of options with checkboxes and get back which ones they ticked. The run waits for the answer.",
		promptSnippet: "Let the user tick which of several options to go ahead with",
		promptGuidelines: [
			"When you would end with several optional fixes or follow-ups the user could pick from, call choose with them instead of listing them in the text, then do the ticked ones. Not for a single yes-or-no question.",
		],
		parameters: Type.Object({
			question: Type.String({ description: "What the user is choosing, a few words" }),
			options: Type.Array(
				Type.Object({
					title: Type.String({ description: "A few words, imperative" }),
					detail: Type.Optional(Type.String({ description: "One sentence on what it means or costs" })),
				}),
			),
		}),

		async execute(_toolCallId, params, _signal, _onUpdate, ctx) {
			const { question, options } = params;
			if (!ctx.hasUI) return { content: [{ type: "text", text: "There is no user to ask." }], details: {} };

			const ticked = await ctx.ui.custom<boolean[] | undefined>(
				(tui, theme, keybindings, done) => {
					const ticks = options.map(() => false);
					let at = 0;
					return {
						handleInput(data: string) {
							if (keybindings.matches(data, "tui.select.cancel")) done(undefined);
							else if (keybindings.matches(data, "tui.select.confirm")) done(ticks);
							else if (matchesKey(data, "up") || data === "k") at = (at + options.length - 1) % options.length;
							else if (matchesKey(data, "down") || data === "j") at = (at + 1) % options.length;
							else if (data === " ") ticks[at] = !ticks[at];
							else if (data === "a") ticks.fill(!ticks.every(Boolean));
							tui.requestRender();
						},
						render(width: number) {
							const inner = Math.max(1, width - 4);
							const edge = (text: string) => theme.fg("borderAccent", text);
							const dim = (text: string) => theme.fg("dim", text);
							const title = ` ${theme.fg("accent", theme.bold(truncateToWidth(question, inner - 2)))} `;
							const row = (line: string) =>
								`${edge("│")} ${line}${" ".repeat(Math.max(0, inner - visibleWidth(line)))} ${edge("│")}`;
							const rows = options.flatMap((option, i) => {
								// Nerd Font checkboxes: nf-md-checkbox_marked and _blank_outline.
								const box = ticks[i] ? theme.fg("warning", "\u{f0132}") : dim("\u{f0131}");
								const name = i === at ? theme.bold(option.title) : theme.fg("muted", option.title);
								const head = `${i === at ? theme.fg("accent", "▸") : " "} ${box} ${name}`;
								const detail = option.detail ? wrapTextWithAnsi(dim(option.detail), inner - 4) : [];
								return [truncateToWidth(head, inner), ...detail.map((line) => `    ${line}`)].map(row);
							});
							const count = `${ticks.filter(Boolean).length}/${options.length}`;
							const keys = dim(`${count} · space tick · a all · enter confirm · esc dismiss`);
							return [
								edge("╭─") + title + edge(`${"─".repeat(Math.max(0, width - 3 - visibleWidth(title)))}╮`),
								...rows,
								row(""),
								row(truncateToWidth(keys, inner)),
								edge(`╰${"─".repeat(Math.max(0, width - 2))}╯`),
							];
						},
						invalidate() {},
					};
				},
				{ blocked: { kind: "question", message: question } },
			);

			const list = (wanted: boolean) =>
				options.filter((_, i) => ticked?.[i] === wanted).map((option) => `- ${option.title}`).join("\n");
			const text = !ticked
				? "The user dismissed the list without choosing."
				: !ticked.some(Boolean)
					? "The user ticked none of them."
					: `The user ticked:\n${list(true)}${ticked.every(Boolean) ? "" : `\n\nNot ticked, leave these alone:\n${list(false)}`}`;
			return { content: [{ type: "text", text }], details: { ticked } };
		},
	});
}
