# IIoT Week 10: ESP32-C6 over Wi-Fi (MQTT, HTTP) and Zigbee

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

## Zigbee (Zigbee2MQTT)

ESP32-C6 (Zigbee End Device) → SONOFF dongle (coordinator) → Zigbee2MQTT → mosquitto → web UI / Python. Board stays on `/dev/ttyACM0`, dongle is a second serial device (Dongle-P: CP210x `10c4:ea60`, `/dev/ttyUSB0`).

| Step | Command | Expected |
|---|---|---|
| Z1 | `nix run '.#zigbee-dongle'` | dongle listed under `/dev/serial/by-id/` |
| Z2 | terminal A `nix run '.#broker'`, B `nix run '.#zigbee2mqtt'` | `Zigbee2MQTT started!`, UI at http://localhost:8080, then `permit_join on` |
| Z3 | flash from the Arduino IDE (below), Serial Monitor at 115200 | `Connected to Zigbee network!`, `Published uplink value to host: 28.30` every 5 s; device appears in the UI with temperature |
| Z4 | toggle state in UI, or `nix run '.#zigbee-cmd' -- ON` | serial `Received command from host -> LED state: ON`, LED on |
| Z5 | `nix run '.#mqtt-sub'` | `[zigbee2mqtt/0x...] {"temperature":28.3,...}` |

Dongle auto-detected from `/dev/serial/by-id`; override with `Z2M_PORT=/dev/ttyUSB0`, adapter with `Z2M_ADAPTER=ember` (Dongle-E). Z2M data: `~/.local/share/zigbee2mqtt`. Re-pair: hold BOOT (GPIO9) > 3 s on the board, then permit join again from the UI.

### Zigbee firmware from the Arduino IDE

Run `arduino-ide` in the devShell (`direnv allow` in the repo), then:

1. File › Preferences › Additional boards manager URLs: `https://espressif.github.io/arduino-esp32/package_esp32_index.json`
2. Tools › Board › Boards Manager: install **esp32 by Espressif Systems** 3.3.x.
3. File › Open: `firmware/05_zigbee/05_zigbee.ino`
4. Tools:
   - Board: **ESP32C6 Dev Module**
   - Port: **/dev/ttyACM0** (the UART port)
   - USB CDC On Boot: **Disabled** (we use the UART port, not native USB)
   - Zigbee Mode: **Zigbee ED (end device)**
   - Partition Scheme: **Zigbee 4MB with spiffs**
5. Upload (→ button), then Tools › Serial Monitor at **115200** baud.

Start `nix run '.#broker'` and `nix run '.#zigbee2mqtt'` before uploading so the board can join while permit join is on.

## Manual flow (what `nix run` does), inside the devShell

1. Credentials: `firmware/common/secrets.h` gets `WIFI_SSID` (pass line 2) and `WIFI_PASSWORD` (pass line 1); `laptop_ip.h` gets the laptop IP for MQTT. Both are git-ignored.
2. Compile (C++ → ELF → flashable images):

```
arduino-cli compile --fqbn esp32:esp32:esp32c6 --library firmware/common --output-dir build/03_wifi_mqtt firmware/03_wifi_mqtt
ls -l build/03_wifi_mqtt
```

| Artifact | What it is | Flash offset (C6) |
|---|---|---|
| `*.ino.bootloader.bin` | 2nd-stage bootloader | `0x0` |
| `*.ino.partitions.bin` | partition table | `0x8000` |
| `boot_app0.bin` (from the core) | OTA data: boot app0 | `0xe000` |
| `*.ino.bin` | your application | `0x10000` |
| `*.ino.merged.bin` | all of the above in one 4 MB image | `0x0` |
| `*.ino.elf` / `*.ino.map` | linked program with symbols / memory map (debugging, not flashed) | |

Zigbee needs board options: `--fqbn 'esp32:esp32:esp32c6:ZigbeeMode=ed,PartitionScheme=zigbee'`.

3. Flash (pick one):

```
arduino-cli upload --fqbn esp32:esp32:esp32c6 -p /dev/ttyACM0 --input-dir build/03_wifi_mqtt firmware/03_wifi_mqtt
esptool --chip esp32c6 -p /dev/ttyACM0 write-flash 0x0 build/03_wifi_mqtt/03_wifi_mqtt.ino.merged.bin
esptool --chip esp32c6 -p /dev/ttyACM0 image-info build/03_wifi_mqtt/03_wifi_mqtt.ino.bin
```

esptool resets the chip into the ROM bootloader over the CH343's DTR/RTS lines, writes over UART, verifies the hash, then hard-resets into the app.

4. Watch it run: `python -m serial.tools.miniterm --dtr 0 --rts 0 /dev/ttyACM0 115200`

Inspect any app: `nix eval --raw '.#apps.x86_64-linux.mqtt.program'` prints the wrapper path; `cat` it (and `cat tools/flash.sh`) to see the exact commands.
