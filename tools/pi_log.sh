# Usage: pi-log [device]   (default /dev/sdb)
# After the Pi has booted once: SD card back in the reader, read why Wi-Fi did or didn't come up.
dev="${1:-/dev/sdb}"
read -r tran type < <(lsblk -dno TRAN,TYPE "$dev")
[ "$tran" = usb ] && [ "$type" = disk ] || { echo "Refusing: $dev is not a USB disk"; exit 1; }
case "$dev" in *[0-9]) root="${dev}p2" ;; *) root="${dev}2" ;; esac
mnt=$(mktemp -d)
sudo mount -o ro "$root" "$mnt"
trap 'sudo umount "$mnt"; rmdir "$mnt"' EXIT

echo "== Booted? (cloud-init status)"
sudo cat "$mnt/var/lib/cloud/data/status.json" 2>/dev/null || echo "no status.json: cloud-init never ran, the Pi did not boot this card"
echo
echo "== cloud-init warnings/errors"
sudo grep -E 'WARNING|ERROR|Traceback' "$mnt/var/log/cloud-init.log" 2>/dev/null | tail -n 20
echo
echo "== netplan written by cloud-init (password hidden)"
sudo sh -c "cat $mnt/etc/netplan/*.yaml" 2>/dev/null | sed 's/\(password:\).*/\1 ***/'
echo
echo "== NetworkManager Wi-Fi log (last boot)"
sudo journalctl -D "$mnt/var/log/journal" -b -u NetworkManager -u wpa_supplicant --no-pager 2>/dev/null \
  | grep -iE 'wlan0|wifi|supplicant|ssid|auth|assoc|activat|fail|regdom' | tail -n 40
echo
echo "== wlan0 MAC (look for it in the phone's hotspot list)"
sudo journalctl -D "$mnt/var/log/journal" -b --no-pager 2>/dev/null | grep -oiE 'wlan0.{0,40}([0-9a-f]{2}:){5}[0-9a-f]{2}' | tail -n 3
