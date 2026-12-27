#!/usr/bin/env bash
# Personal UEFI installer for the official Arch Linux live ISO.
set -euo pipefail

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

packages=(
    base base-devel linux linux-firmware mkinitcpio xfsprogs dosfstools
    grub efibootmgr sudo networkmanager vim git
    nvidia-open nvidia-utils nvidia-settings egl-wayland
    pipewire pipewire-audio pipewire-alsa pipewire-pulse wireplumber alsa-utils
    ly hyprland hyprlauncher xdg-desktop-portal-hyprland xorg-xwayland
    kitty ghostty ttf-dejavu
)

check_disk() {
    local disk=$1 info size mounts
    [[ $disk =~ ^/dev/((sd|vd|xvd)[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)$ && -b $disk ]] ||
        die 'Choose a whole disk, e.g. /dev/nvme0n1 or /dev/sda.'
    [[ $(lsblk -dnro TYPE,RO "$disk") == 'disk 0' ]] || die 'Not a writable disk.'
    size=$(lsblk -dnbo SIZE "$disk")
    (( size >= 20 * 1024**3 )) || die 'Use a disk of at least 20 GiB.'

    # MOUNTPOINTS includes [SWAP]. Also reject active LVM, RAID and dm-crypt.
    info=$(lsblk -nrpo TYPE,MOUNTPOINTS "$disk")
    awk 'NF != 1 || ($1 != "disk" && $1 != "part") {exit 1}' <<< "$info" ||
        die "$disk is mounted or in use. Check lsblk before continuing."
    mounts=$(findmnt -rn -o TARGET)
    if grep -qE '^/mnt(/|$)' <<< "$mounts"; then
        die '/mnt or a directory below it is already mounted.'
    fi
}

partition_disk() {
    sfdisk --lock=yes --wipe always --wipe-partitions always "$1" <<'GPT'
label: gpt
size=4GiB, type=U, name="EFI"
size=4GiB, type=S, name="swap"
type=L, name="root"
GPT
}

install_system() {
    local disk=$1 prefix=$1 efi swap root root_uuid boot_uuid swap_uuid
    [[ $disk != *[0-9] ]] || prefix+=p
    efi=${prefix}1
    swap=${prefix}2
    root=${prefix}3

    partition_disk "$disk"
    udevadm settle
    [[ -b $efi && -b $swap && -b $root ]] || die 'Partition devices did not appear.'
    mkfs.fat -F 32 "$efi"
    mkswap "$swap"
    mkfs.xfs -f "$root"
    mount "$root" /mnt
    mount --mkdir -o umask=0077 "$efi" /mnt/boot

    pacstrap -K /mnt "${packages[@]}"

    # Write only this disk's swap, not any active swaps from the live system.
    root_uuid=$(blkid -p -s UUID -o value "$root")
    boot_uuid=$(blkid -p -s UUID -o value "$efi")
    swap_uuid=$(blkid -p -s UUID -o value "$swap")
    cat > /mnt/etc/fstab <<EOF
UUID=$root_uuid  /      xfs   defaults    0 0
UUID=$boot_uuid  /boot  vfat  umask=0077  0 2
UUID=$swap_uuid  none   swap  defaults    0 0
EOF
}

configure_system() {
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
visudo -c
passwd -l root
sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf
systemctl enable NetworkManager.service
# Give Ly the first console; leave the other TTYs available for recovery.
systemctl enable ly@tty1.service
systemctl disable getty@tty1.service
systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service

# The EFI system partition contains the kernel, initramfs and GRUB.
mkinitcpio -P
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB
grub-mkconfig -o /boot/grub/grub.cfg
CHROOT

    # Never embed the password in shell code, a file or a command argument.
    printf '%s:%s\n' "$username" "$password" | arch-chroot /mnt chpasswd
    unset password
}

main() {
    (( EUID == 0 )) || die 'Run as root from the Arch Linux ISO.'
    [[ -d /run/archiso && -d /sys/firmware/efi/efivars ]] ||
        die 'Boot the Arch Linux ISO in UEFI mode.'
    local cmd username password repeat machine disk confirmation reboot_choice
    for cmd in pacstrap pacman arch-chroot sfdisk udevadm mkfs.fat mkfs.xfs mkswap blkid lsblk findmnt; do
        command -v "$cmd" >/dev/null || die "Missing live ISO tool: $cmd"
    done
    case $(awk '/^vendor_id/ {print $3; exit}' /proc/cpuinfo) in
        AuthenticAMD) packages+=(amd-ucode) ;;
        GenuineIntel) packages+=(intel-ucode) ;;
    esac

    echo 'arch-ez | Arch Linux + Hyprland + NVIDIA open kernel modules'
    read -rp 'Username: ' username
    [[ $username =~ ^[a-z_][a-z0-9_-]{0,31}$ && $username != root ]] || die 'Invalid username.'
    if getent passwd "$username" >/dev/null; then
        die 'Choose a username that is not already a system account.'
    fi
    while true; do
        IFS= read -rsp "Password for $username: " password
        echo
        IFS= read -rsp 'Confirm password: ' repeat
        echo
        [[ -n $password && $password == "$repeat" ]] && break
        echo 'Enter matching, non-empty passwords.'
    done
    unset repeat
    read -rp 'Hostname: ' machine
    [[ $machine =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || die 'Invalid hostname.'

    echo 'Checking Arch mirrors and packages before partitioning...'
    pacman -Sy --noconfirm
    pacman -Si "${packages[@]}" >/dev/null
    lsblk -o PATH,SIZE,TYPE,MODEL,SERIAL,MOUNTPOINTS
    read -rp 'Whole disk to install on (e.g. /dev/nvme0n1): ' disk
    check_disk "$disk"
    lsblk -o PATH,SIZE,TYPE,MODEL,SERIAL,FSTYPE,LABEL "$disk"
    echo "WARNING: ALL DATA on $disk will be erased."
    echo 'New GPT: 4 GiB FAT32 /boot | 4 GiB swap | all remaining space XFS /'
    read -rp "Type ERASE $disk to continue: " confirmation
    [[ $confirmation == "ERASE $disk" ]] || die 'Cancelled. No disks changed.'
    check_disk "$disk"
    install_system "$disk"
    configure_system

    umount /mnt/boot /mnt
    echo "Installation complete. After reboot, select Hyprland in Ly and log in as $username."
    read -rp 'Reboot now? [y/N] ' reboot_choice
    if [[ $reboot_choice =~ ^[Yy]$ ]]; then
        reboot
    fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
