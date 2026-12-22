# Subagents
- Use subagents for independent read-heavy work: codebase exploration, log and test triage, review. Keep edits in the main thread.
- Pick each subagent's model yourself: `gpt-6-luna` for file lookups and bulk reads, `gpt-6.1-terra` for search and discovery that needs judgment, `gpt-6.2-sol` for design, review and hard debugging.
- Start `gpt-6.3-astra` agents when you judge the task needs them.

# Sharing
- Never include Codex or Claude session links or IDs in commits, PRs, issues, comments, or anything else that leaves this machine.
