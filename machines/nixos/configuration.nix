{ pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/common.nix
    ../../modules/users.nix
    ../../modules/sway.nix
    ../../modules/power.nix
    ../../modules/overlays.nix
  ];

  networking.hostName = "nixos";

  # Lets this machine build the Raspberry Pi's system (machines/pi).
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  # The built-in microphone sits next to the fan and the keyboard. Apps get it
  # through RNNoise instead: a second source that takes the fan, the keys and
  # the room out, and that is the default because it outranks the real one
  # (priority 2009).
  services.pipewire.extraConfig.pipewire."60-microphone-denoise"."context.modules" = [{
    name = "libpipewire-module-filter-chain";
    args = {
      "node.description" = "Noise Cancelling Microphone";
      "media.name" = "Noise Cancelling Microphone";
      "filter.graph".nodes = [{
        type = "ladspa";
        name = "rnnoise";
        plugin = "${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so";
        label = "noise_suppressor_mono";
        control = {
          "VAD Threshold (%)" = 50.0;
          "VAD Grace Period (ms)" = 200;
          "Retroactive VAD Grace (ms)" = 0;
        };
      }];
      "capture.props" = {
        "node.name" = "capture.rnnoise_source";
        "node.passive" = true;
        "audio.rate" = 48000;
        # Named, or as the default source it would listen to itself.
        "target.object" = "alsa_input.pci-0000_04_00.6.analog-stereo";
      };
      "playback.props" = {
        "node.name" = "rnnoise_source";
        "media.class" = "Audio/Source";
        "audio.rate" = 48000;
        "priority.session" = 2500;
      };
    };
  }];
  # Call apps turn the microphone up by themselves (it was found at +60 dB,
  # clipping on room noise). They are refused; wpctl and pavucontrol are not.
  services.pipewire.extraConfig.pipewire-pulse."60-keep-microphone-gain"."pulse.rules" = [{
    matches = [
      { "application.process.binary" = "~.*(Discord|electron|chrom|firefox|zoom|teams|telegram).*"; }
      { "application.name" = "~.*(Discord|Chromium|Chrome|Firefox|WEBRTC).*"; }
    ];
    actions.quirks = [ "block-source-volume" ];
  }];

  # Laptop-specific hardware
  home-manager.users.lucy.imports = [ ../../home/laptop.nix ];
}
