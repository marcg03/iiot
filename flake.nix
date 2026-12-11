{
  description = "IIoT: ESP32-C6 over Wi-Fi (MQTT and HTTP), Raspberry Pi 4 broker";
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
        python = pkgs.python3.withPackages (ps: [
          ps.pyserial
          ps.paho-mqtt
        ]);

        # arduino-cli in nixpkgs runs inside an FHS env, so Espressif's prebuilt toolchain works on NixOS.
        flashTool = pkgs.writeShellApplication {
          name = "flash";
          runtimeInputs = [ pkgs.arduino-cli python pkgs.iproute2 pkgs.gnugrep pkgs.gnused pkgs.coreutils ];
          text = builtins.readFile ./tools/flash.sh;
        };

        mosquittoConf = pkgs.writeText "mosquitto.conf" ''
          listener 1883 0.0.0.0
          allow_anonymous true
        '';

        piWifi = pkgs.writeShellApplication {
          name = "pi-wifi";
          runtimeInputs = [ pkgs.util-linux pkgs.gnused pkgs.gnugrep pkgs.coreutils ];
          text = builtins.readFile ./tools/pi_wifi.sh;
        };
        piSd = pkgs.writeShellApplication {
          name = "pi-sd";
          runtimeInputs = [ piWifi pkgs.curl pkgs.xz pkgs.util-linux pkgs.parted pkgs.openssl pkgs.gawk pkgs.gnused pkgs.gnugrep pkgs.coreutils ];
          text = builtins.readFile ./tools/pi_sd.sh;
        };
        piLog = pkgs.writeShellApplication {
          name = "pi-log";
          runtimeInputs = [ pkgs.util-linux pkgs.systemd pkgs.gnugrep pkgs.gnused pkgs.coreutils ];
          text = builtins.readFile ./tools/pi_log.sh;
        };
        piTool = pkgs.writeShellApplication {
          name = "pi";
          runtimeInputs = [ pkgs.nmap pkgs.iproute2 pkgs.openssh pkgs.sshpass pkgs.mosquitto pkgs.gawk pkgs.gnused pkgs.coreutils ];
          text = ''
            export PI_LISTENER=${./tools/pi_cloud_listener.py}
            export CA_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
          '' + builtins.readFile ./tools/pi.sh;
        };

        app = name: text: {
          type = "app";
          program = "${pkgs.writeShellApplication {
            inherit name text;
            runtimeInputs = [ flashTool python pkgs.mosquitto pkgs.iproute2 pkgs.gnused pkgs.coreutils ];
          }}/bin/${name}";
        };
      in
      {
        packages = { inherit piSd piWifi piLog piTool; };

        apps = {
          hello = app "hello" "flash 01_hello";
          wifi = app "wifi" "flash 02_wifi";
          mqtt = app "mqtt" "flash 03_wifi_mqtt";
          http = app "http" "flash 04_wifi_http";
          monitor = app "monitor" ''exec python -m serial.tools.miniterm --dtr 0 --rts 0 "''${PORT:-/dev/ttyACM0}" 115200'';
          broker = app "broker" ''
            echo "Broker on 0.0.0.0:1883, laptop IP $(ip -4 route get 1.1.1.1 | sed -n 's/.* src \([0-9.]*\).*/\1/p')"
            # nixos-firewall-tool works with both the iptables and nftables firewall backends
            if fwtool=$(command -v nixos-firewall-tool); then
              echo "Opening port 1883 in the NixOS firewall until reboot (sudo)"
              sudo "$fwtool" open tcp 1883 || echo "Could not open 1883; add networking.firewall.allowedTCPPorts = [ 1883 ];"
            else
              echo "nixos-firewall-tool not found: make sure port 1883 is open (networking.firewall.allowedTCPPorts = [ 1883 ];)"
            fi
            exec mosquitto -c ${mosquittoConf}
          '';
          mqtt-sub = app "mqtt-sub" ''exec python ${./tools/mqtt_sub.py} "$@"'';
          mqtt-cmd = app "mqtt-cmd" ''exec python ${./tools/mqtt_cmd.py} "$@"'';

          # Raspberry Pi 4 as the MQTT broker (lab C1: ESP32 -> phone hotspot -> Pi)
          pi-sd = { type = "app"; program = "${piSd}/bin/pi-sd"; };
          pi-wifi = { type = "app"; program = "${piWifi}/bin/pi-wifi"; };
          pi-log = { type = "app"; program = "${piLog}/bin/pi-log"; };
          pi-ssh = { type = "app"; program = "${pkgs.writeShellScript "pi-ssh" ''exec ${piTool}/bin/pi ssh "$@"''}"; };
          pi-broker = { type = "app"; program = "${pkgs.writeShellScript "pi-broker" ''exec ${piTool}/bin/pi broker'' }"; };
          pi-sub = { type = "app"; program = "${pkgs.writeShellScript "pi-sub" ''exec ${piTool}/bin/pi sub''}"; };
          pi-pub = { type = "app"; program = "${pkgs.writeShellScript "pi-pub" ''exec ${piTool}/bin/pi pub''}"; };

          # Lab C2: cloud broker (public EMQX, TLS 8883), same SD card, no reflash
          pi-cloud-sub = { type = "app"; program = "${pkgs.writeShellScript "pi-cloud-sub" ''exec ${piTool}/bin/pi cloud-sub''}"; };
          pi-cloud-pub = { type = "app"; program = "${pkgs.writeShellScript "pi-cloud-pub" ''exec ${piTool}/bin/pi cloud-pub''}"; };
        };

        devShells.default = pkgs.mkShell {
          packages = [
            pkgs.bashInteractive
            pkgs.arduino-cli
            pkgs.esptool
            pkgs.mosquitto
            python
            flashTool
          ];
          shellHook = ''
            export ARDUINO_BOARD_MANAGER_ADDITIONAL_URLS=https://espressif.github.io/arduino-esp32/package_esp32_index.json
          '';
        };
      }
    );
}
