#!/usr/bin/env bash
set -euo pipefail

# Run from the Arch ISO.
if [[ $EUID != 0 || ! -d /run/archiso || ! -d /sys/firmware/efi ]]; then
    echo 'Boot the Arch ISO in UEFI mode and run as root.'
    exit 1
fi

read -rp 'Username: ' username
IFS= read -rsp 'Password: ' password
echo
read -rp 'Hostname [arch]: ' machine
machine=${machine:-arch}
[[ $username =~ ^[a-zA-Z_][a-zA-Z0-9_-]{0,31}$ && $username != root && -n $password ]] || {
    echo 'Enter a valid username and a non-empty password.'
    exit 1
}

if [[ ${1:-} == --resume ]]; then
    disk=${2:?Missing disk}
    action=resume
else
    mapfile -t disks < <(lsblk -dnpo NAME,SIZE,MODEL,SERIAL -Q 'TYPE=="disk" && !RO && NAME !~ "zram"')
    PS3='Disk number: '
    select choice in "${disks[@]}"; do
        [[ -n $choice ]] || continue
        disk=${choice%% *}
        break
    done

    # GPT labels survive even when filesystem autodetection failed.
    if [[ $(lsblk -nr -o PARTLABEL -Q 'TYPE=="part"' "$disk") == $'EFI\nswap\nroot' ]]; then
        read -rp "Found arch-ez on $disk. Continue without formatting? [y/N, or type erase to wipe] " confirm
        case ${confirm,,} in
            y|yes) action=resume ;;
            erase) action=erase ;;
            *) exit 0 ;;
        esac
    else
        read -rp "Erase ALL data on $disk and install Arch? [y/N] " confirm
        [[ ${confirm,,} =~ ^y(es)?$ ]] || exit 0
        action=erase
    fi
fi

prefix=$disk
[[ $disk != *[0-9] ]] || prefix+=p
efi=${prefix}1
swap=${prefix}2
root=${prefix}3

if [[ $action == erase ]]; then
    if ! lsblk -nrpo TYPE,MOUNTPOINTS "$disk" | awk 'NF != 1 || $1 !~ /^(disk|part)$/ {exit 1}' || mountpoint -q /mnt; then
        echo "$disk or /mnt is in use. Nothing erased."
        exit 1
    fi

    # 4 GiB EFI, 4 GiB swap, everything else XFS.
    sfdisk --lock=yes --wipe always --wipe-partitions always "$disk" <<'GPT'
label: gpt
size=4GiB, type=U, name="EFI"
size=4GiB, type=S, name="swap"
type=L, name="root"
GPT
    udevadm settle
    mkfs.fat -F 32 "$efi"
    mkswap "$swap"
    mkfs.xfs -f "$root"
    udevadm settle
fi

# Don't rely on filesystem autodetection immediately after mkfs.
if mountpoint -q /mnt; then
    findmnt -rn -M /mnt -S "$root" -t xfs >/dev/null || { echo '/mnt is in use.'; exit 1; }
else
    mount -t xfs "$root" /mnt
fi
if [[ $action == resume ]] && [[ -n $(ls -A /mnt) || $(blkid -p -s TYPE -o value "$swap") != swap ]]; then
    echo 'Expected a freshly formatted arch-ez disk. Stopping before pacstrap.'
    exit 1
fi
mount --mkdir -t vfat -o umask=0077 "$efi" /mnt/boot

# Install Arch and the desktop.
ucode=()
case $(awk '/^vendor_id/ {print $3; exit}' /proc/cpuinfo) in
    AuthenticAMD) ucode=(amd-ucode) ;;
    GenuineIntel) ucode=(intel-ucode) ;;
esac
pacstrap -K /mnt base base-devel linux linux-firmware "${ucode[@]}" \
    mkinitcpio xfsprogs dosfstools grub efibootmgr sudo networkmanager vim git \
    nvidia-open nvidia-utils nvidia-settings egl-wayland \
    pipewire pipewire-audio pipewire-alsa pipewire-pulse wireplumber alsa-utils \
    ly hyprland hyprlauncher xdg-desktop-portal-hyprland xorg-xwayland \
    kitty ghostty ttf-dejavu

genfstab -U /mnt | awk '$3 != "swap"' > /mnt/etc/fstab
swap_uuid=$(blkid -p -s UUID -o value "$swap")
echo "UUID=$swap_uuid none swap defaults 0 0" >> /mnt/etc/fstab

# Configure the installed system.
arch-chroot /mnt /bin/bash -seu -- "$username" "$machine" <<'CHROOT'
username=$1
machine=$2
ln -sf /usr/share/zoneinfo/Asia/Baghdad /etc/localtime
hwclock --systohc
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
echo 'LANG=en_US.UTF-8' > /etc/locale.conf
echo 'KEYMAP=us' > /etc/vconsole.conf
printf '%s\n' "$machine" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   $machine.localdomain $machine
EOF

useradd -m -G wheel -s /bin/bash "$username"
echo '%wheel ALL=(ALL:ALL) ALL' > /etc/sudoers.d/10-wheel
chmod 0440 /etc/sudoers.d/10-wheel
passwd -l root
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf
systemctl enable NetworkManager.service ly@tty1.service
systemctl disable getty@tty1.service
systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service

mkinitcpio -P
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB
grub-mkconfig -o /boot/grub/grub.cfg
CHROOT

printf '%s:%s\n' "$username" "$password" | arch-chroot /mnt chpasswd
unset password
umount /mnt/boot /mnt
echo 'Done. After reboot, select Hyprland in Ly.'
read -rp 'Reboot now? [y/N] ' answer
if [[ $answer == [yY] ]]; then reboot; fi
