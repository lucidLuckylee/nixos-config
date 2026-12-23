{
  description = "LucidLuckylee's NixOS Configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager.url = "github:nix-community/home-manager/master";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # macOS system configuration (the M4 Mac shares home/shared.nix)
    nix-darwin.url = "github:nix-darwin/nix-darwin/master";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    # Neovim configuration from GitHub
    nvim.url = "github:lucidLuckylee/leon";

    # Rust toolchain manager (replaces rustup on NixOS)
    fenix.url = "github:nix-community/fenix";
    fenix.inputs.nixpkgs.follows = "nixpkgs";

    # Track the coding agent CLIs independently of the system package pin.
    nixpkgs-cli.url = "github:NixOS/nixpkgs/master";

    # Pi provider that runs on the Claude subscription through Claude Code.
    pi-claude-code.url = "github:earendil-works/pi-claude-code";
    pi-claude-code.flake = false;
  };

  outputs = { nixpkgs, home-manager, nix-darwin, nvim, fenix, nixpkgs-cli, pi-claude-code, ... }:
    let
      system = "x86_64-linux";
      cliOverlay = _: prev:
        # Imported rather than taken from legacyPackages so the unfree
        # allowance below applies — claude-code is unfree.
        let fresh = import nixpkgs-cli {
              inherit (prev.stdenv.hostPlatform) system;
              config.allowUnfree = true;
            };
        in { inherit (fresh) codex claude-code pi-coding-agent; };

      sharedModule = {
        _module.args = { inherit nvim; };
        home-manager.extraSpecialArgs = { inherit pi-claude-code; };
        nixpkgs.overlays = [ fenix.overlays.default cliOverlay ];
      };
      mkNixos = host: nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          (./machines + "/${host}/configuration.nix")
          home-manager.nixosModules.home-manager
          sharedModule
        ];
      };
    in {
      nixosConfigurations = {
        nixos = mkNixos "nixos";
        desktop = mkNixos "desktop";
        # Raspberry Pi 3: headless gateway, none of the desktop modules.
        pi = nixpkgs.lib.nixosSystem {
          modules = [ ./machines/pi/configuration.nix ];
        };
      };

      # Mac configuration (Apple Silicon)
      #   darwin-rebuild switch --flake .#mac
      darwinConfigurations.mac = nix-darwin.lib.darwinSystem {
        modules = [
          ./machines/mac/configuration.nix
          home-manager.darwinModules.home-manager
          sharedModule
        ];
      };
    };
}
