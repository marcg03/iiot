# IIoT Week 10: ESP32-C6 over Wi-Fi (MQTT and HTTP)

Board: ESP32-C6, USB in the **UART** port (CH343, `/dev/ttyACM0`; override with `PORT=...`). Every step is one `nix run` from the repo root: it installs the ESP32 core/libs on first use, builds, flashes and opens the serial monitor (Ctrl+] quits).

Wi-Fi credentials come from `pass`: entry `hotspot` (override with `PASS_ENTRY=...`), line 1 = password, line 2 = SSID (or run with `WIFI_SSID=<name>`). They're written at flash time to the git-ignored `firmware/common/secrets.h`, never to the repo or the Nix store. Without `pass`, fill that file by hand. Port access: `sudo chmod a+rw /dev/ttyACM0`, or permanently `users.users.marcg.extraGroups = [ "dialout" ];`.

| Step | Command | Expected |
|---|---|---|
| 1 | `nix run '.#hello'` | `hello from ESP32-C6 #0, #1...`, LED red/green |
| 2 | `nix run '.#wifi'` | `connected, IP 192.168.x.y` |
| 3 | terminal A `nix run '.#broker'`, B `nix run '.#mqtt-sub'`, C `nix run '.#mqtt'` | B shows `[esp32c6/only/telemetry] {"temp_c":...}` every 5 s |
| 3b | `nix run '.#mqtt-cmd' -- ON` / `OFF` | serial `[MQTT CMD] esp32c6/only/cmd: ON`, LED on/off |
| 4 | `nix run '.#http'` | serial `Open http://<ESP32_IP>/` |
| 4b | browser `http://<ESP32_IP>/`, `curl http://<ESP32_IP>/status`, `curl -X POST "http://<ESP32_IP>/led?state=ON"` | page with temp + LED; JSON; LED toggles |

`nix run '.#monitor'` reopens the serial monitor without flashing.

MQTT: the flash step writes the laptop's IP into the firmware automatically, so the ESP32 connects to the laptop's broker (mosquitto, standing in for aedes). `nix run '.#broker'` opens 1883 in the NixOS firewall until reboot (asks for sudo); permanent alternative: `networking.firewall.allowedTCPPorts = [ 1883 ];`. Laptop and ESP32 must be on the same 2.4 GHz network.

Topics: `esp32c6/only/telemetry` (ESP32 → JSON every 5 s), `esp32c6/only/cmd` (`ON`/`OFF` → ESP32).

# Lab C1: Raspberry Pi 4 as the MQTT broker

ESP32 (here: the laptop) → phone hotspot (router) → Raspberry Pi (Mosquitto). The Pi gets a fresh Raspberry Pi OS Lite (64-bit) on the SD card and joins the same hotspot as the laptop (`pass show hotspot`). Login `ai4ci` / `123`, hostname `raspberrypi`.

| Step | Command | Expected |
|---|---|---|
| 1 | SD card in the USB reader: `nix run '.#pi-sd'` (default `/dev/sdb`) | type `yes`, image written, `Done.` (`nix run '.#pi-wifi'` redoes only the Wi-Fi part on an existing card) |
| 2 | card into the Pi, hotspot on, laptop on the hotspot, power the Pi, wait ~2 min: `nix run '.#pi-ssh'` | `>> Pi is at 10.x.y.z`, prompt `ai4ci@raspberrypi:~ $` |
| 3 | `nix run '.#pi-broker'` | Mosquitto installed, `LISTEN ... 0.0.0.0:1883`, Pi IP printed |
| 4 | terminal A `nix run '.#pi-sub'`, terminal B `nix run '.#pi-pub'` | B prints `Publishing: ...` every 3 s, A shows `ai4ci/esp32/data {"msg_id": 1, "status": "ok"}`, 2, 3... |

What each app does (the manual flow):

- `pi-sd`: refuses anything that isn't a USB disk under 64 GB. Downloads `raspios_lite_arm64_latest` once to `~/.cache/iiot-pi` and checks its SHA-256, then `xz -dc image | sudo dd of=/dev/sdb bs=4M conv=fsync`. It mounts the first partition (`bootfs`, FAT) and writes the cloud-init files that Raspberry Pi Imager would write: `user-data` (hostname, timezone Europe/Bucharest, keyboard us, user with hashed password, SSH with password login), `meta-data`, plus an empty `ssh` file; cloud-init applies them on first boot. Wi-Fi is done by `pi-wifi`, because this image ignores cloud-init's `network-config`: it writes a NetworkManager profile `hotspot.nmconnection` (SSID/password from pass, 0600) on the root partition, adds `cfg80211.ieee80211_regdom=RO` to `cmdline.txt` and clears a saved Wi-Fi rfkill block.
- `pi-log`: if the Pi never shows up, put the card back in the reader: it mounts the root partition read-only and shows whether cloud-init ran, its errors, the netplan Wi-Fi config and the NetworkManager log from the last boot.
- `pi-ssh`: finds the Pi without mDNS. It probes every address of the laptop's subnet once (`nmap -sn -PS22`) so the ARP table fills, then picks the address whose MAC starts with a Raspberry Pi vendor prefix (`ip neigh`). Then it runs `ssh ai4ci@<ip>` with the password filled in. `PI_IP=<ip>` skips the search. Extra args run as a command on the Pi.
- `pi-broker`: over SSH, `sudo apt-get install -y mosquitto mosquitto-clients`, writes `/etc/mosquitto/conf.d/local.conf` (`listener 1883 0.0.0.0`, `allow_anonymous true`), enables and restarts the service, shows `ss -tln | grep 1883` and `hostname -I`.
- `pi-sub`: `mosquitto_sub -h localhost -t ai4ci/esp32/data -v` on the Pi. `pi-pub`: the laptop stands in for the ESP32 (no board needed): every 3 s it runs `mosquitto_pub -h <pi-ip> -t ai4ci/esp32/data -m '{"msg_id": N, "status": "ok"}'`, the same topic and payload as the lab's sketch, over the hotspot.

# Lab C2: cloud MQTT broker (same SD card, no reflash)

ESP32 (here: the laptop) → hotspot → internet → cloud broker → internet → hotspot → Raspberry Pi. The broker is the public EMQX broker `broker.emqx.io` on TLS port 8883: no account, no password. Both sides connect out to it; nothing listens on the Pi.

| Step | Command | Expected |
|---|---|---|
| 1 | terminal A `nix run '.#pi-cloud-sub'` | `Connected to broker.emqx.io:8883 (rc=Success)`, `Subscribed to 'ai4ci/esp32/data'` |
| 2 | terminal B `nix run '.#pi-cloud-pub'` | B prints `[Publish] {"mode":"C2","msg_id":1,...}` every 3 s, A prints each one with a timestamp |

- `pi-cloud-sub`: over SSH, installs `python3-paho-mqtt` on the Pi if missing, copies `tools/pi_cloud_listener.py` to `~/pi_cloud_listener.py` and runs it. It is the lab's listener without username/password (public broker), with `tls_set(CERT_REQUIRED)` so the broker's certificate is checked.
- `pi-cloud-pub`: on the laptop, every 3 s `mosquitto_pub -h broker.emqx.io -p 8883 --cafile <CA bundle> -t ai4ci/esp32/data -m '{"mode":"C2","msg_id":N,"uptime_s":S}'`.
- The topic is public, so anyone else on it shows up too; `"mode":"C2"` and the `msg_id` sequence mark yours.
