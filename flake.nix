{
  description = "IIoT: ESP32-C6 over Wi-Fi (MQTT, HTTP) and Zigbee2MQTT";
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

        app = name: text: {
          type = "app";
          program = "${pkgs.writeShellApplication {
            inherit name text;
            runtimeInputs = [ flashTool python pkgs.mosquitto pkgs.zigbee2mqtt pkgs.usbutils pkgs.iproute2 pkgs.gnused pkgs.coreutils ];
          }}/bin/${name}";
        };
      in
      {
        apps = {
          hello = app "hello" "flash 01_hello";
          wifi = app "wifi" "flash 02_wifi";
          mqtt = app "mqtt" "flash 03_wifi_mqtt";
          http = app "http" "flash 04_wifi_http";
          zigbee = app "zigbee" "flash 05_zigbee ZigbeeMode=ed,PartitionScheme=zigbee";
          zigbee-dongle = app "zigbee-dongle" ''
            echo "USB serial devices (10c4:ea60 CP210x = SONOFF Dongle-P, 1a86:55d4 = Dongle-E, 1a86:55d3 = ESP32 board):"
            lsusb | grep -Ei '10c4|1a86|303a' || true
            echo
            ls -l /dev/serial/by-id/ 2>/dev/null || echo "no /dev/serial/by-id (nothing plugged in?)"
          '';
          zigbee2mqtt = app "zigbee2mqtt" ''
            data="''${ZIGBEE2MQTT_DATA:-$HOME/.local/share/zigbee2mqtt}"
            port="''${Z2M_PORT:-}"
            if [ -z "$port" ]; then
              for p in /dev/serial/by-id/*; do
                case "$p" in *[Ss]onoff*|*[Zz]igbee*|*CP210*|*SLZB*) port="$p"; break ;; esac
              done
            fi
            [ -n "$port" ] || { echo "No Zigbee dongle found. Run: nix run '.#zigbee-dongle', then Z2M_PORT=/dev/ttyUSB0 nix run '.#zigbee2mqtt'"; exit 1; }
            case "$port" in *V2*|*Dongle_E*|*_E_*) adapter="''${Z2M_ADAPTER:-ember}" ;; *) adapter="''${Z2M_ADAPTER:-zstack}" ;; esac
            [ -w "$port" ] || { echo "Can't write $port. Quick fix: sudo chmod a+rw $(readlink -f "$port")"; exit 1; }
            mkdir -p "$data"
            if [ ! -f "$data/configuration.yaml" ]; then
              printf '%s\n' \
                "homeassistant:" "  enabled: false" \
                "frontend:" "  enabled: true" "  port: 8080" \
                "mqtt:" "  base_topic: zigbee2mqtt" "  server: mqtt://localhost:1883" \
                "serial:" "  port: $port" "  adapter: $adapter" > "$data/configuration.yaml"
              echo "Wrote $data/configuration.yaml"
            fi
            echo "Dongle $port (adapter $adapter). Web UI: http://localhost:8080"
            echo "Permit join is switched on for 254 s once Zigbee2MQTT is online."
            (
              until mosquitto_sub -h localhost -t zigbee2mqtt/bridge/state -C 1 -W 300 2>/dev/null | grep -q online; do sleep 2; done
              mosquitto_pub -h localhost -t zigbee2mqtt/bridge/request/permit_join -m '{"time":254}' && echo ">> permit_join on for 254 s"
            ) &
            export ZIGBEE2MQTT_DATA="$data" ZIGBEE2MQTT_CONFIG_SERIAL_PORT="$port" ZIGBEE2MQTT_CONFIG_SERIAL_ADAPTER="$adapter"
            cd "$data"  # z2m runs `git rev-parse` in cwd; outside a git repo it skips a rebuild
            exec zigbee2mqtt
          '';
          zigbee-cmd = app "zigbee-cmd" ''exec python ${./tools/zigbee_cmd.py} "$@"'';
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
        };

        devShells.default = pkgs.mkShell {
          packages = [
            pkgs.bashInteractive
            pkgs.arduino-cli
            pkgs.arduino-ide
            pkgs.esptool
            pkgs.mosquitto
            pkgs.zigbee2mqtt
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
