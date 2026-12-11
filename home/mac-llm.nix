{ pkgs, lib, config, ... }:
let
  piKnownHosts = pkgs.writeText "desktop-wake-known-hosts" ''
    desktop-wake-pi ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM321wCa4cv1wheKRAUp4EftzjGKepWrGX0uwRpmu3KL
  '';
  proxy = pkgs.writeShellApplication {
    name = "mac-llm-ssh-proxy";
    runtimeInputs = [ pkgs.netcat-openbsd pkgs.openssh ];
    text = ''
      # The public port forward ends at the Pi, which relays to the Mac.
      jump=(-W 192.168.1.191:22 -p 2223 -o HostKeyAlias=desktop-wake-pi
        -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${piKnownHosts}
        lucy@home.munchy.gay)
      case "''${MAC_LLM_ROUTE:-auto}" in
        lan) exec nc 192.168.1.191 22 ;;
        public) exec ssh "''${jump[@]}" ;;
        auto)
          if nc -z -w 2 192.168.1.191 22; then
            exec nc 192.168.1.191 22
          fi
          exec ssh "''${jump[@]}"
          ;;
        *) echo "MAC_LLM_ROUTE must be auto, lan or public" >&2; exit 1 ;;
      esac
    '';
  };
  # Separate explicit SSH config avoids interactive TTY settings and pins the
  # Mac's host key.
  sshConfig = pkgs.writeText "mac-llm-ssh-config" ''
    Host MacLLM
      HostName home.munchy.gay
      Port 2223
      ProxyCommand ${proxy}/bin/mac-llm-ssh-proxy
      User lee
      RequestTTY no
      StrictHostKeyChecking yes
      HostKeyAlias mac-llm
      UserKnownHostsFile ${pkgs.writeText "mac-llm-known-hosts" ''
        mac-llm ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDu2uN52fnfRHaVsX03qMXg0PCZYx8U/KX7cB+hInR5+
      ''}
  '';
  helper = name: action: pkgs.writeShellApplication {
    inherit name;
    runtimeInputs = [ pkgs.python3 pkgs.claude-code pkgs.openssh ];
    text = ''
${lib.optionalString (!pkgs.stdenv.hostPlatform.isDarwin) "export MAC_LLM_SSH_CONFIG=${sshConfig}"}
      export MAC_LLM_MCP_CONFIG=${config.home.file.".config/mac-llm/mcp.json".source}
      exec python3 ${./mac-llm.py} ${action} "$@"
    '';
  };
in {
  home.packages = [
    (helper "mac-code" "code")
    (helper "mac-code-status" "status")
  ];
}
