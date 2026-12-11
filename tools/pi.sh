# Usage: pi <ssh|broker|sub|pub|cloud-sub|cloud-pub> [args]. Talks to the Raspberry Pi over the hotspot.
# Finds the Pi by its MAC vendor prefix (Raspberry Pi OUIs) after a quick sweep of the laptop's subnet,
# so it works without mDNS (raspberrypi.local). PI_IP=... skips the search.
user=ai4ci
password=123
topic="ai4ci/esp32/data"
cloud="broker.emqx.io"
ouis='^(b8:27:eb|dc:a6:32|e4:5f:01|d8:3a:dd|28:cd:c1|2c:cf:67|88:a2:9e)'

find_pi() {
  [ -n "${PI_IP:-}" ] && { echo "$PI_IP"; return; }
  dev=$(ip -4 route get 1.1.1.1 | sed -n 's/.* dev \([^ ]*\).*/\1/p')
  cidr=$(ip -4 -o addr show dev "$dev" | awk '{print $4}' | head -n1)
  echo ">> Looking for the Pi on $cidr ($dev)" >&2
  # One TCP probe to port 22 on every address: fills the ARP table and lists SSH servers
  self=${cidr%/*}
  ssh_hosts=$(nmap -n -Pn -p22 --open -oG - "$cidr" 2>/dev/null | awk '/22\/open/ {print $2}' | grep -vxF "$self" || true)
  ip=$(ip neigh show dev "$dev" | awk -v re="$ouis" '$2=="lladdr" && tolower($3) ~ re {print $1; exit}')
  # Fallback (e.g. randomized MAC): the only other machine with SSH open on the hotspot
  [ -n "$ip" ] || ip=$(printf '%s\n' "$ssh_hosts" | sed -n 1p)
  if [ -z "$ip" ]; then
    echo "Pi not found on $cidr. Devices seen on the hotspot:" >&2
    ip neigh show dev "$dev" | grep lladdr >&2 || echo "  (none)" >&2
    echo "Check the phone's hotspot device list; if the Pi is there: PI_IP=<its ip> nix run '.#pi-ssh'" >&2
    echo "If it is not there: nix run '.#pi-log' with the SD card back in the reader" >&2
    exit 1
  fi
  echo ">> Pi is at $ip" >&2
  echo "$ip"
}

ssh_pi() {
  ip=$1; shift
  sshpass -p "$password" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -t \
    "$user@$ip" "$@"
}

cmd="${1:-ssh}"; shift || true
ip=""
[ "$cmd" = cloud-pub ] || ip=$(find_pi)
case "$cmd" in
  ssh) ssh_pi "$ip" "$@" ;;
  broker)
    # shellcheck disable=SC2016 # runs on the Pi, expands there
    ssh_pi "$ip" '
      set -e
      echo ">> Installing Mosquitto"
      sudo apt-get update
      sudo apt-get install -y mosquitto mosquitto-clients
      printf "listener 1883 0.0.0.0\nallow_anonymous true\n" | sudo tee /etc/mosquitto/conf.d/local.conf
      sudo systemctl enable mosquitto
      sudo systemctl restart mosquitto
      echo ">> Listening:"
      ss -tln | grep 1883
      echo ">> Pi IP for the ESP32: $(hostname -I)"' ;;
  sub) ssh_pi "$ip" mosquitto_sub -h localhost -t "'$topic'" -v ;;
  pub)
    # Stands in for the ESP32 sketch: same topic and payload, every 3 s (Ctrl+C stops)
    n=0
    while true; do
      n=$((n + 1))
      msg="{\"msg_id\": $n, \"status\": \"ok\"}"
      mosquitto_pub -h "$ip" -t "$topic" -m "$msg"
      echo "Publishing: $msg"
      sleep 3
    done ;;
  cloud-sub)
    # Lab C2: Pi runs a Python subscriber that connects OUT to the cloud broker over TLS
    ssh_pi "$ip" 'dpkg -s python3-paho-mqtt >/dev/null 2>&1 || { sudo apt-get update && sudo apt-get install -y python3-paho-mqtt; }'
    ssh_pi "$ip" 'cat > pi_cloud_listener.py' < "$PI_LISTENER"
    ssh_pi "$ip" python3 pi_cloud_listener.py "$cloud" ;;
  cloud-pub)
    # Lab C2: the laptop stands in for the ESP32 and publishes to the cloud broker over TLS
    n=0
    start=$(date +%s)
    while true; do
      n=$((n + 1))
      msg="{\"mode\":\"C2\",\"msg_id\":$n,\"uptime_s\":$(( $(date +%s) - start ))}"
      mosquitto_pub -h "$cloud" -p 8883 --cafile "$CA_FILE" -t "$topic" -m "$msg"
      echo "[Publish] $msg"
      sleep 3
    done ;;
  *) echo "Usage: pi <ssh|broker|sub|pub|cloud-sub|cloud-pub>"; exit 1 ;;
esac
