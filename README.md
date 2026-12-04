# IIoT Week 10: ESP32-C6 over Wi-Fi (MQTT and HTTP)

Board: ESP32-C6, USB in the **UART** port (CH343, `/dev/ttyACM0`; override with `PORT=...`). Every step is one `nix run` from the repo root: it installs the ESP32 core/libs on first use, builds, flashes and opens the serial monitor (Ctrl+] quits).

Wi-Fi credentials come from `pass`: entry `hotspot` (override with `PASS_ENTRY=...`), line 1 = password, plus a line `ssid: <name>` (or run with `WIFI_SSID=<name>`). They're written at flash time to the git-ignored `firmware/common/secrets.h`, never to the repo or the Nix store. Without `pass`, fill that file by hand. Port access: `sudo chmod a+rw /dev/ttyACM0`, or permanently `users.users.marcg.extraGroups = [ "dialout" ];`.

| Step | Command | Expected |
|---|---|---|
| 1 | `nix run '.#hello'` | `hello from ESP32-C6 #0, #1...`, LED red/green |
| 2 | `nix run '.#wifi'` | `connected, IP 192.168.x.y` |
| 3 | terminal A `nix run '.#broker'`, B `nix run '.#mqtt-sub'`, C `nix run '.#mqtt'` | B shows `[esp32c6/only/telemetry] {"temp_c":...}` every 5 s |
| 3b | `nix run '.#mqtt-cmd' -- ON` / `OFF` | serial `[MQTT CMD] esp32c6/only/cmd: ON`, LED on/off |
| 4 | `nix run '.#http'` | serial `Open http://<ESP32_IP>/` |
| 4b | browser `http://<ESP32_IP>/`, `curl http://<ESP32_IP>/status`, `curl -X POST "http://<ESP32_IP>/led?state=ON"` | page with temp + LED; JSON; LED toggles |

`nix run '.#monitor'` reopens the serial monitor without flashing.

MQTT: the flash step writes the laptop's IP into the firmware automatically, so the ESP32 connects to the laptop's broker (mosquitto, standing in for aedes). NixOS's firewall blocks 1883 by default: `sudo iptables -I nixos-fw -p tcp --dport 1883 -j nixos-fw-accept` (or `networking.firewall.allowedTCPPorts = [ 1883 ];`). Laptop and ESP32 must be on the same 2.4 GHz network.

Topics: `esp32c6/only/telemetry` (ESP32 → JSON every 5 s), `esp32c6/only/cmd` (`ON`/`OFF` → ESP32).
