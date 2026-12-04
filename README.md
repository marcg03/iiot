# IIoT project: ESP32-C6 + MFRC522 RFID

Wi-Fi part: the ESP32-C6 reads a card UID, ignores the same card for 5 s, and POSTs `{"uid":"A3FA1F2D"}` to a Flask logger on the laptop (time, UID hex, decimal).

## Wiring (MFRC522 → ESP32-C6), 3.3 V only

| MFRC522 | ESP32-C6 |
|---|---|
| 3.3V | 3V3 (never 5V) |
| GND | GND |
| SDA (SS) | GPIO18 |
| SCK | GPIO21 |
| MOSI | GPIO19 |
| MISO | GPIO20 |
| RST | GPIO22 |
| IRQ | not connected |

Plug USB into the board's **UART** port (CH343, `1a86:55d3`, `/dev/ttyACM0`).

## One-time setup

```
direnv allow
arduino-cli core update-index
arduino-cli core install esp32:esp32
arduino-cli lib install MFRC522
```

Serial port without sudo: add `users.users.marcg.extraGroups = [ "dialout" ];` to your NixOS config, `nixos-rebuild switch`, log out and back in. Quick temporary fix: `sudo chmod a+rw /dev/ttyACM0`.

## Steps (each one builds on the previous)

Flash any step, then watch serial (Ctrl+] to quit):

```
arduino-cli compile -u -p $PORT --fqbn $FQBN firmware/01_hello
python -m serial.tools.miniterm $PORT 115200
```

| Step | Sketch | Expected serial output |
|---|---|---|
| 1 | `firmware/01_hello` | `hello from ESP32-C6 #0`, `#1`, ... and the RGB LED toggles red/green |
| 2 | `firmware/02_rfid_uid` | `MFRC522 version 0x92 ok` (0x91/0x88/0xB2 also fine), then `UID A3FA1F2D` per card |
| 3 | `firmware/03_wifi` | `connected, IP 192.168.x.y` |
| 4 | `firmware/04_rfid_wifi` | `Card A3FA1F2D` then `POST A3FA1F2D -> 200` |

Steps 3 and 4 need Wi-Fi credentials (2.4 GHz network): `cp firmware/03_wifi/secrets.h.example firmware/03_wifi/secrets.h` and edit (same for `04_rfid_wifi`). `secrets.h` is git-ignored.

## Laptop server (step 4)

```
python server/server.py
```

It prints the `SERVER_URL` to put in `secrets.h` and logs each card to the terminal and `uids.csv`. NixOS's firewall blocks port 5000 by default; open it for this session with `sudo iptables -I nixos-fw -p tcp --dport 5000 -j nixos-fw-accept` (or add `networking.firewall.allowedTCPPorts = [ 5000 ];`).

Test without the board: `curl -X POST localhost:5000/uid -H 'Content-Type: application/json' -d '{"uid":"A3FA1F2D"}'`
