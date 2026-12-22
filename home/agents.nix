# How the coding agents behave: Claude Code's settings, global memory and
# output style, and the settings and global instructions of Codex and Pi.
# MCP servers for all three live in mcp.nix.
{ pkgs, lib, config, ... }:
let
  plansRepo = "git@github.com:lucidLuckylee/plans.git";
  plansDir = "${config.home.homeDirectory}/Plans";
  # Rules every agent follows, wrapped by what is specific to each.
  coding = builtins.readFile ./agents/coding.md;
  # Codex and Pi have no output styles, so their AGENTS.md carries these.
  responses = builtins.readFile ./agents/responses.md;
  knowledgeBase = builtins.readFile ./agents/knowledge-base.md;

  # Fresh notes on every session; a failed pull just leaves them as they were.
  pullPlans = [{
    matcher = "startup|resume";
    hooks = [{
      type = "command";
      command = "git -C ${plansDir} pull --ff-only --quiet || true";
      timeout = 30;
    }];
  }];

  # ── Claude Code global settings (merged into ~/.claude/settings.json) ──
  claudeSettings = {
    model = "opus";
    outputStyle = "Concise";

    permissions = {
      allow = [
        "WebFetch(domain:github.com)"
        "WebFetch(domain:raw.githubusercontent.com)"
        "WebSearch"
      ];
      defaultMode = "auto";
    };

    sandbox = {
      filesystem = {
        allowRead = [ "/nix/store/**" ];
      };
    };

    enabledPlugins = {
      "dev-browser@dev-browser-marketplace" = true;
      "rust-analyzer-lsp@claude-plugins-official" = true;
      "frontend-design@claude-plugins-official" = true;
    };

    hooks.SessionStart = pullPlans;
  };

  claudeManagedSettings = pkgs.writeText "claude-managed-settings.json"
    (builtins.toJSON claudeSettings);
in {
  imports = [ ./mac-llm.nix ];

  programs.claude-code = {
    enable = true;
    package = null; # shared.nix installs claude-code itself
    context = coding + builtins.readFile ./agents/claude/CLAUDE.md + knowledgeBase;
    outputStyles.concise = ./agents/claude/concise.md;
  };

  programs.codex = {
    enable = true;
    # Codex keeps project and hook trust in config.toml, so the
    # settings below are merged into a writable file.
    mutableSettings = true;
    context = coding + builtins.readFile ./agents/codex/AGENTS.md + responses + knowledgeBase;
    hooks.SessionStart = pullPlans;

    settings = {
      model = "gpt-6.3-astra";

      # Counterpart of Claude's auto mode: commands run sandboxed in the
      # workspace and anything beyond it goes to the automatic reviewer.
      approval_policy = "on-request";
      approvals_reviewer = "auto_review";
      sandbox_mode = "workspace-write";
      # The notes repo and cargo's shared build dir sit outside every workspace.
      sandbox_workspace_write.writable_roots = [
        plansDir
        "${config.home.homeDirectory}/.cache/cargo-build"
      ];

      web_search = "live";
      # Repos that only carry instructions for Claude still get them read.
      project_doc_fallback_filenames = [ "CLAUDE.md" ];
    };
  };

  # Laptop and desktop only, billed per token against the Claude API.
  programs.pi-coding-agent = {
    enable = pkgs.stdenv.hostPlatform.isLinux;
    # Pi writes its own preferences to settings.json, so it stays writable.
    mutableSettings = true;
    settings = {
      defaultProvider = "anthropic";
      defaultModel = "claude-opus-5-6";
      # Ghostty draws a progress bar on the surface while Pi works.
      terminal.showTerminalProgress = true;
      # task-tree.ts shows the task list instead; Ctrl+T brings thinking back.
      hideThinkingBlock = true;
      theme = "holo";
    };
    context = coding + builtins.readFile ./agents/pi/AGENTS.md + responses + knowledgeBase;
  };

  # Pi asks pass for the API key when it first needs it, so the key never sits
  # on disk. Merged, because /login keeps other providers in the same file.
  home.activation.setupPiAuth = lib.mkIf config.programs.pi-coding-agent.enable (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      PI_AUTH="$HOME/.pi/agent/auth.json"
      mkdir -p "$HOME/.pi/agent"
      [ -f "$PI_AUTH" ] || echo '{}' > "$PI_AUTH"
      ${pkgs.jq}/bin/jq \
        --arg key '!${config.programs.password-store.package}/bin/pass show claude/API/pi' \
        '.anthropic = {type: "api_key", key: $key}' "$PI_AUTH" > "$PI_AUTH.tmp" \
        && mv "$PI_AUTH.tmp" "$PI_AUTH"
      chmod 600 "$PI_AUTH"
    ''
  );

  # Pi's hooks are extensions; this one is the SessionStart hook above. The
  # pull is not awaited, so being offline does not hold up startup.
  home.file.".pi/agent/extensions/pull-plans.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    text = ''
      import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

      export default function (pi: ExtensionAPI) {
        pi.on("session_start", (event) => {
          if (event.reason !== "startup" && event.reason !== "resume") return;
          void pi
            .exec("git", ["-C", "${plansDir}", "pull", "--ff-only", "--quiet"], { timeout: 30000 })
            .catch(() => {});
        });
      }
    '';
  };

  # A finished run rings the bell: Ghostty then asks for attention, so an
  # unfocused session turns its Sway workspace urgent. No notification daemon
  # runs here, so OSC 777 notifications would go nowhere.
  home.file.".pi/agent/extensions/bell.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    text = ''
      import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

      export default function (pi: ExtensionAPI) {
        pi.on("agent_settled", (_event, ctx) => {
          if (ctx.mode === "tui") process.stdout.write("\x07");
        });
      }
    '';
  };

  # Pi in the desktop's palette; the file hot-reloads when it changes.
  home.file.".pi/agent/themes/holo.json" = lib.mkIf config.programs.pi-coding-agent.enable {
    text = builtins.toJSON (import ./agents/pi/theme.nix (import ./colors.nix));
  };

  # One line per tool call under the model's task list; see the file's header.
  home.file.".pi/agent/extensions/task-tree.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/task-tree.ts;
  };

  # Rounded line boxes around the editor, user messages, `!` commands and
  # dialogs, and the startup header.
  home.file.".pi/agent/extensions/frames.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/frames.ts;
  };

  # A small model names each session after its subject.
  home.file.".pi/agent/extensions/session-name.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/session-name.ts;
  };

  # Publishes each session's state for the bar's overview (quickshell/Agents.qml).
  home.file.".pi/agent/extensions/presence.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/presence.ts;
  };

  # A web_search tool that runs on the Anthropic key; see the file's header.
  home.file.".pi/agent/extensions/web-search.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/web-search.ts;
  };

  # sudo asks for approval and the password in a Pi dialog; see the file's header.
  home.file.".pi/agent/extensions/sudo.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/sudo.ts;
  };

  # Merge managed Claude settings recursively, preserving other preferences.
  home.activation.setupClaudeSettings =
    lib.hm.dag.entryAfter [ "writeBoundary" "linkGeneration" ] ''
      CLAUDE_SETTINGS="$HOME/.claude/settings.json"
      mkdir -p "$HOME/.claude"
      # An earlier generation left a store symlink here; it would also make the
      # tmp-file rename below land in the store.
      [ -L "$CLAUDE_SETTINGS" ] && rm "$CLAUDE_SETTINGS"

      if [ -f "$CLAUDE_SETTINGS" ]; then
        # Recursive merge with the managed side winning, so a nested key Nix
        # does not name (an imperatively granted permission, say) survives.
        # enabledPlugins is wholly Nix's, so a plugin dropped here is disabled.
        ${pkgs.jq}/bin/jq -s '(.[0] | del(.env.CLAUDE_CODE_SUBAGENT_MODEL, .enabledPlugins)) * .[1]' \
          "$CLAUDE_SETTINGS" ${claudeManagedSettings} \
          > "$CLAUDE_SETTINGS.tmp" \
          && mv "$CLAUDE_SETTINGS.tmp" "$CLAUDE_SETTINGS"
      else
        install -m 644 ${claudeManagedSettings} "$CLAUDE_SETTINGS"
      fi
    '';

  # Every machine gets the notes repo at rebuild; offline only warns.
  home.activation.clonePlans = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    [ -d ${plansDir}/.git ] || ${pkgs.git}/bin/git clone --quiet ${plansRepo} ${plansDir} || true
  '';
}
