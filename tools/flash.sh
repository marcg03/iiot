# Usage: flash <sketch-dir-name> [extra fqbn options]. Run from the repo root.
sketch="$1"
fqbn="esp32:esp32:esp32c6${2:+:$2}"
port="${PORT:-/dev/ttyACM0}"
dir="$PWD/firmware/$sketch"
export ARDUINO_BOARD_MANAGER_ADDITIONAL_URLS=https://espressif.github.io/arduino-esp32/package_esp32_index.json

[ -d "$dir" ] || { echo "Run this from the repo root (no $dir)"; exit 1; }

common="$PWD/firmware/common"
# Wi-Fi credentials: from `pass` (entry $PASS_ENTRY, default "hotspot": line 1 = password,
# line 2 or an "ssid: <name>" line = SSID; WIFI_SSID env overrides), else from a hand-written secrets.h.
if grep -q '"secrets.h"' "$dir"/*.ino; then
  entry="${PASS_ENTRY:-hotspot}"
  if command -v pass >/dev/null && pw_entry=$(pass show "$entry" 2>/dev/null); then
    pw=$(printf '%s\n' "$pw_entry" | head -n1)
    ssid="${WIFI_SSID:-$(printf '%s\n' "$pw_entry" | sed -n 's/^ssid: *//Ip' | head -n1)}"
    [ -n "$ssid" ] || ssid=$(printf '%s\n' "$pw_entry" | sed -n 2p)
    if [ -z "$ssid" ]; then
      echo "No SSID: put the SSID on line 2 of 'pass edit $entry', or run with WIFI_SSID=<name>"
      exit 1
    fi
    esc() { printf '%s' "$1" | sed 's/[\\"]/\\&/g'; }
    umask 077
    printf '#define WIFI_SSID "%s"\n#define WIFI_PASSWORD "%s"\n' "$(esc "$ssid")" "$(esc "$pw")" > "$common/secrets.h"
    echo ">> Wi-Fi: SSID '$ssid', password from pass entry '$entry'"
  elif [ ! -f "$common/secrets.h" ]; then
    cp "$common/secrets.h.example" "$common/secrets.h"
    echo "No pass entry '$entry'. Created firmware/common/secrets.h: fill it in, then run this again."
    exit 1
  fi
fi

if ! arduino-cli core list | grep -q '^esp32:esp32 *3.3.13'; then
  echo ">> First run: installing ESP32 Arduino core 3.3.13 (a few minutes)"
  arduino-cli core update-index
  arduino-cli core install esp32:esp32@3.3.13
fi
arduino-cli lib list | grep -q '^PubSubClient ' || arduino-cli lib install PubSubClient

ip=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
echo "#define LAPTOP_IP \"${ip:-127.0.0.1}\"" > "$common/laptop_ip.h"

if [ ! -w "$port" ]; then
  echo "Can't write $port. Quick fix: sudo chmod a+rw $port"
  echo "Permanent: users.users.${USER:-you}.extraGroups = [ \"dialout\" ]; then rebuild and log in again."
  exit 1
fi

echo ">> Building $sketch for $fqbn, uploading to $port"
out="$PWD/build/$sketch"
arduino-cli compile --upload --port "$port" --fqbn "$fqbn" \
  --library "$common" --output-dir "$out" "$dir"
echo ">> Artifacts in build/$sketch (flashed: bootloader 0x0, partitions 0x8000, boot_app0 0xe000, app 0x10000)"
echo ">> Serial monitor (Ctrl+] to quit)"
exec python -m serial.tools.miniterm --dtr 0 --rts 0 "$port" 115200
