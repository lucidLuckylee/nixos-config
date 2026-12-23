# How the coding agents behave: Claude Code's settings, global memory and
# output style, and the settings and global instructions of Codex and Pi.
# MCP servers for all three live in mcp.nix.
{ pkgs, lib, config, pi-claude-code, ... }:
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

  # Sends a typed or a spoken prompt to a Pi session; see agents/pi/pi-send.py
  # and inbox.ts. The bar's Pi menu has the button for speech, and holding
  # Space in Pi dictates (voice.ts). Speech is transcribed on this machine by
  # Parakeet, which knows English and German among others and takes about a
  # second for a sentence on the laptop, a sixth of what whisper's `small` took.
  voiceModel = pkgs.fetchurl {
    url = "https://huggingface.co/ggml-org/parakeet-GGUF/resolve/main/ggml-parakeet-tdt-0.6b-v3-q8_0.bin";
    sha256 = "4d64e9e96c2792186d072fde0034df0ad670cf680a2f53069052ead827fd600e";
  };
  # parakeet-cli of nixpkgs crashes on start (a ggml assertion): it is built
  # against llama-cpp's ggml. With whisper.cpp's own ggml it runs, and that one
  # has to be told to use AVX2, which nixpkgs leaves off. Without SDL the
  # example that needs llama-cpp is not built.
  parakeet = (pkgs.whisper-cpp.override { withSDL = false; }).overrideAttrs (old: {
    cmakeFlags = builtins.filter (flag: !lib.hasInfix "WHISPER_USE_SYSTEM_LLAMA" flag) old.cmakeFlags ++ [
      "-DGGML_NATIVE=OFF" "-DGGML_AVX=ON" "-DGGML_AVX2=ON" "-DGGML_FMA=ON" "-DGGML_F16C=ON" "-DGGML_BMI2=ON"
    ];
    doInstallCheck = false;
  });
  piSend = pkgs.writeShellApplication {
    name = "pi-send";
    runtimeInputs = [ pkgs.python3 pkgs.pipewire parakeet ];
    text = ''PI_VOICE_MODEL=${voiceModel} exec python3 ${./agents/pi/pi-send.py} "$@"'';
  };

  # Reads text from stdin out loud, for speak.ts. Piper runs on this machine;
  # it needs three seconds to start and is faster than speech after that.
  # Piper looks for the voice's config next to it, whatever -c says.
  piperVoice = pkgs.linkFarm "piper-voice" (map (suffix: {
    name = "voice${suffix}";
    path = pkgs.fetchurl {
      url = "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/medium/en_US-lessac-medium${suffix}";
      sha256 = {
        ".onnx" = "5efe09e69902187827af646e1a6e9d269dee769f9877d17b16b1b46eeaaf019f";
        ".onnx.json" = "efe19c417bed055f2d69908248c6ba650fa135bc868b0e6abb3da181dab690a0";
      }.${suffix};
    };
  }) [ ".onnx" ".onnx.json" ]);
  piSpeak = pkgs.writeShellApplication {
    name = "pi-speak";
    runtimeInputs = [ pkgs.piper-tts pkgs.pipewire ];
    text = ''
      piper -m ${piperVoice}/voice.onnx --output-raw 2> /dev/null \
        | pw-play --rate 22050 --channels 1 --format s16 --raw -
    '';
  };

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

  # Laptop and desktop only. The anthropic provider bills per token against the
  # Claude API, claude-code (extension below) uses the Claude subscription.
  programs.pi-coding-agent = {
    enable = pkgs.stdenv.hostPlatform.isLinux;
    # Pi writes its own preferences to settings.json, so it stays writable.
    mutableSettings = true;
    settings = {
      defaultProvider = "claude-code";
      defaultModel = "claude-fable-5-2";
      defaultThinkingLevel = "xhigh";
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

  # A click on an image opens it in imv; see the file's header. The binds are
  # what a browser's lightbox would do.
  home.file.".pi/agent/extensions/image-view.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/image-view.ts;
  };
  xdg.configFile."imv/config" = lib.mkIf config.programs.pi-coding-agent.enable {
    text = ''
      [binds]
      <Ctrl+plus> = zoom 1
      <Ctrl+minus> = zoom -1
      <Ctrl+0> = reset
      <Escape> = quit
    '';
  };

  # A choose tool: the model offers follow-ups as a list with checkboxes.
  home.file.".pi/agent/extensions/choose.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/choose.ts;
  };

  # A subagent tool: side tasks go to a headless Pi; see the file's header.
  home.file.".pi/agent/extensions/subagent.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/subagent.ts;
  };

  # Prompts from outside the terminal: the bar's Pi menu sends what is typed
  # or said there to a session (quickshell/AgentsMenu.qml); pi-send does the
  # same from a shell.
  home.file.".pi/agent/extensions/inbox.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/inbox.ts;
  };
  home.packages = lib.mkIf config.programs.pi-coding-agent.enable [ piSend piSpeak ];

  # Hold Space in Pi's editor to dictate into it; pi-send listens and transcribes.
  home.file.".pi/agent/extensions/voice.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/voice.ts;
  };

  # A web_search tool that runs on the Claude subscription; see the file's header.
  home.file.".pi/agent/extensions/web-search.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/web-search.ts;
  };

  # The claude-code provider: Claude models on the subscription Claude Code is
  # logged into (`claude auth login`), next to the API-billed anthropic ones.
  home.file.".pi/agent/extensions/claude-code" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = pi-claude-code;
  };

  # /speak has Pi read its answers out loud.
  home.file.".pi/agent/extensions/speak.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/speak.ts;
  };

  # A reload tool, so Pi picks up a change to these files without /reload, and
  # a rebuild that changed any of them tells the open sessions the same.
  home.file.".pi/agent/extensions/reload.ts" = lib.mkIf config.programs.pi-coding-agent.enable {
    source = ./agents/pi/reload.ts;
  };
  home.activation.reloadPi = lib.mkIf config.programs.pi-coding-agent.enable (
    lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      if [[ -v oldGenPath ]] && ! ${pkgs.diffutils}/bin/diff -rq \
          "$oldGenPath/home-files/.pi/agent" "$newGenPath/home-files/.pi/agent" > /dev/null 2>&1; then
        # The activation service has no session environment.
        XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" run ${piSend}/bin/pi-send --reload || true
      fi
    ''
  );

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
