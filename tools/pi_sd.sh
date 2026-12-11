# Usage: pi-sd [device]   (default /dev/sdb)
# Writes Raspberry Pi OS Lite (64-bit, latest) to the SD card and pre-configures it for headless
# first boot with cloud-init: hostname raspberrypi, user ai4ci / 123, SSH on, Wi-Fi = phone hotspot.
dev="${1:-/dev/sdb}"
url="https://downloads.raspberrypi.com/raspios_lite_arm64_latest"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/iiot-pi"
hostname=raspberrypi
user=ai4ci
password=123
country=RO
timezone=Europe/Bucharest

# --- 1. Safety: only ever write a removable USB disk (the card reader), never the laptop SSD
[ -b "$dev" ] || { echo "No block device $dev. Plug in the card reader and check with: lsblk"; exit 1; }
read -r tran type size model < <(lsblk -dnbo TRAN,TYPE,SIZE,MODEL "$dev")
if [ "$type" != disk ] || [ "$tran" != usb ]; then
  echo "Refusing: $dev is TRAN=$tran TYPE=$type, not a USB disk."; lsblk -o NAME,TRAN,SIZE,MODEL,MOUNTPOINTS; exit 1
fi
if [ "$size" -gt $((64 * 1024 * 1024 * 1024)) ]; then
  echo "Refusing: $dev is larger than 64 GB, that is not the SD card."; exit 1
fi
if lsblk -nro MOUNTPOINTS "$dev" | grep -qxE '/|/nix|/nix/store|/boot|/data|/cache|/home'; then
  echo "Refusing: $dev holds a system mount."; exit 1
fi

# --- 2. Wi-Fi credentials from pass (same entry as the ESP32 firmware)
entry="${PASS_ENTRY:-hotspot}"
pw_entry=$(pass show "$entry") || { echo "Need 'pass show $entry' (line 1 password, line 2 SSID)"; exit 1; }
wifi_pw=$(printf '%s\n' "$pw_entry" | head -n1)
wifi_ssid="${WIFI_SSID:-$(printf '%s\n' "$pw_entry" | sed -n 2p)}"
[ -n "$wifi_ssid" ] || { echo "No SSID on line 2 of 'pass edit $entry'"; exit 1; }

# --- 3. Download the image once (cached), checking its SHA-256
mkdir -p "$cache"
real=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$url")
img="$cache/$(basename "$real")"
if [ ! -f "$img" ]; then
  echo ">> Downloading $(basename "$real") (~500 MB)"
  curl -fL --progress-bar -o "$img.part" "$real"
  mv "$img.part" "$img"
fi
echo ">> Checking SHA-256"
want=$(curl -fsSL "$real.sha256" | awk '{print $1}')
have=$(sha256sum "$img" | awk '{print $1}')
[ "$want" = "$have" ] || { echo "Checksum mismatch, deleting $img: run again"; rm -f "$img"; exit 1; }

# --- 4. Confirm, then write
echo
lsblk -o NAME,TRAN,SIZE,MODEL,MOUNTPOINTS "$dev"
echo
echo "About to ERASE $dev ($model, $((size / 1000000000)) GB) and write $(basename "$img")."
printf 'Type yes to continue: '
read -r answer
[ "$answer" = yes ] || { echo "Aborted."; exit 1; }

for part in $(lsblk -nlpo NAME "$dev" | tail -n +2); do sudo umount "$part" 2>/dev/null || true; done
echo ">> Writing (a few minutes)"
xz -dc "$img" | sudo dd of="$dev" bs=4M conv=fsync status=progress
sudo blockdev --rereadpt "$dev" || sudo partprobe "$dev" || true
sleep 2

# --- 5. Headless config on the FAT boot partition (bootfs = partition 1), read by cloud-init on first boot
case "$dev" in *[0-9]) boot="${dev}p1" ;; *) boot="${dev}1" ;; esac
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -b "$boot" ] && break; sleep 1; done
mnt=$(mktemp -d)
sudo mount "$boot" "$mnt"
trap 'sudo umount "$mnt" 2>/dev/null; rmdir "$mnt"' EXIT

hash=$(openssl passwd -6 "$password")
yq() { printf '"%s"' "$(printf '%s' "$1" | sed 's/[\\"]/\\&/g')"; }

sudo tee "$mnt/user-data" >/dev/null <<EOF
#cloud-config
hostname: $hostname
manage_etc_hosts: true
timezone: $timezone
keyboard:
  model: pc105
  layout: us
users:
  - name: $user
    groups: users,adm,sudo,gpio,i2c,spi,dialout,video,netdev
    shell: /bin/bash
    lock_passwd: false
    passwd: $(yq "$hash")
    sudo: ALL=(ALL) NOPASSWD:ALL
enable_ssh: true
ssh_pwauth: true
EOF

sudo tee "$mnt/network-config" >/dev/null <<EOF
network:
  version: 2
  wifis:
    renderer: NetworkManager
    wlan0:
      dhcp4: true
      regulatory-domain: "$country"
      access-points:
        $(yq "$wifi_ssid"):
          password: $(yq "$wifi_pw")
      optional: true
EOF

sudo tee "$mnt/meta-data" >/dev/null <<EOF
instance-id: iiot-$(date +%s)
EOF
sudo touch "$mnt/ssh"
sync
echo ">> Boot partition now has:"; ls "$mnt"
echo
echo "Done. Wi-Fi '$wifi_ssid', user $user / $password, hostname $hostname."
echo "Next: card into the Pi, hotspot on, power the Pi, wait ~2 min, then: nix run '.#pi-ssh'"
