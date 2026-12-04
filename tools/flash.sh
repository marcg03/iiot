# Usage: flash <sketch-dir-name> [extra fqbn options]. Run from the repo root.
sketch="$1"
fqbn="esp32:esp32:esp32c6${2:+:$2}"
port="${PORT:-/dev/ttyACM0}"
dir="$PWD/firmware/$sketch"
export ARDUINO_BOARD_MANAGER_ADDITIONAL_URLS=https://espressif.github.io/arduino-esp32/package_esp32_index.json

[ -d "$dir" ] || { echo "Run this from the repo root (no $dir)"; exit 1; }

common="$PWD/firmware/common"
if [ ! -f "$common/secrets.h" ]; then
  cp "$common/secrets.h.example" "$common/secrets.h"
  echo "Created firmware/common/secrets.h: put your Wi-Fi SSID/password in it, then run this again."
  exit 1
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
arduino-cli compile --upload --port "$port" --fqbn "$fqbn" \
  --library "$common" "$dir"
echo ">> Serial monitor (Ctrl+] to quit)"
exec python -m serial.tools.miniterm --dtr 0 --rts 0 "$port" 115200
