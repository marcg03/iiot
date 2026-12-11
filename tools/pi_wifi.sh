# Usage: pi-wifi [device]   (default /dev/sdb)
# Puts the hotspot Wi-Fi straight onto the SD card, without cloud-init:
#   rootfs  /etc/NetworkManager/system-connections/hotspot.nmconnection (root, 0600, from pass)
#   rootfs  /var/lib/systemd/rfkill/*wlan -> 0 (Pi OS keeps Wi-Fi soft-blocked until a country is set)
#   bootfs  cmdline.txt += cfg80211.ieee80211_regdom=RO (Wi-Fi country)
dev="${1:-/dev/sdb}"
country=RO

read -r tran type size < <(lsblk -dnbo TRAN,TYPE,SIZE "$dev")
if [ "$type" != disk ] || [ "$tran" != usb ] || [ "$size" -gt $((64 * 1024 * 1024 * 1024)) ]; then
  echo "Refusing: $dev is not a USB disk under 64 GB."; lsblk -o NAME,TRAN,SIZE,MODEL,MOUNTPOINTS; exit 1
fi

entry="${PASS_ENTRY:-hotspot}"
pw_entry=$(pass show "$entry") || { echo "Need 'pass show $entry' (line 1 password, line 2 SSID)"; exit 1; }
wifi_pw=$(printf '%s\n' "$pw_entry" | head -n1)
wifi_ssid="${WIFI_SSID:-$(printf '%s\n' "$pw_entry" | sed -n 2p)}"
[ -n "$wifi_ssid" ] || { echo "No SSID on line 2 of 'pass edit $entry'"; exit 1; }

case "$dev" in *[0-9]) p="${dev}p" ;; *) p="$dev" ;; esac
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -b "${p}2" ] && break; sleep 1; done
for part in $(lsblk -nlpo NAME "$dev" | tail -n +2); do sudo umount "$part" 2>/dev/null || true; done
boot=$(mktemp -d)
root=$(mktemp -d)
sudo mount "${p}1" "$boot"
sudo mount "${p}2" "$root"
trap 'sudo umount "$boot" "$root" 2>/dev/null; rmdir "$boot" "$root"' EXIT

conn="$root/etc/NetworkManager/system-connections/hotspot.nmconnection"
sudo install -d -m 0700 "$(dirname "$conn")"
sudo install -m 0600 /dev/null "$conn"
sudo tee "$conn" >/dev/null <<EOF
[connection]
id=hotspot
type=wifi
autoconnect=true

[wifi]
mode=infrastructure
ssid=$wifi_ssid

[wifi-security]
key-mgmt=wpa-psk
psk=$wifi_pw

[ipv4]
method=auto

[ipv6]
method=auto
EOF
echo ">> NetworkManager profile 'hotspot' for '$wifi_ssid' written"

found=0
for f in "$root"/var/lib/systemd/rfkill/*wlan; do
  [ -e "$f" ] || continue
  echo 0 | sudo tee "$f" >/dev/null
  found=1
done
[ "$found" = 1 ] && echo ">> Wi-Fi rfkill state set to unblocked" || echo ">> No saved rfkill state yet (fine on a never-booted card)"

if ! grep -q 'cfg80211.ieee80211_regdom=' "$boot/cmdline.txt"; then
  sudo sed -i "1 s/\$/ cfg80211.ieee80211_regdom=$country/" "$boot/cmdline.txt"
fi
echo ">> cmdline.txt: $(cat "$boot/cmdline.txt")"
sync
echo "Done. Card into the Pi, power it, wait ~1 min, then: nix run '.#pi-ssh'"
