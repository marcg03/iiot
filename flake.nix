{
  description = "A basic flake with a shell";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  inputs.systems.url = "github:nix-systems/default";
  inputs.flake-utils = {
    url = "github:numtide/flake-utils";
    inputs.systems.follows = "systems";
  };

  outputs =
    { nixpkgs, flake-utils, ... }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
      in
      {
        devShells.default = pkgs.mkShell {
          packages = [
            pkgs.bashInteractive
            pkgs.arduino-cli # nixpkgs wraps it in an FHS env, so Espressif's toolchain runs on NixOS
            pkgs.esptool
            (pkgs.python3.withPackages (ps: [
              ps.flask
              ps.pyserial
              ps.paho-mqtt
              ps.bleak
            ]))
          ];
          shellHook = ''
            export ARDUINO_BOARD_MANAGER_ADDITIONAL_URLS=https://espressif.github.io/arduino-esp32/package_esp32_index.json
            export FQBN=esp32:esp32:esp32c6
            export PORT=/dev/ttyACM0
          '';
        };
      }
    );
}
