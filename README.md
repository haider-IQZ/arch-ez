# arch-ez

My personal Arch Linux installer for a UEFI PC with an NVIDIA GPU. It uses the stock Arch `linux` kernel and matching `nvidia-open` modules, not the previous CachyOS kernel or zram setup.

**This erases the entire selected disk, including Windows, recovery partitions and any existing home directory.** Back up first. This is not a dual-boot installer.

## Disk layout

| GPT partition | Size | Format | Use |
| --- | --- | --- | --- |
| 1 | 4 GiB | FAT32 | EFI system partition mounted at `/boot` |
| 2 | 4 GiB | Linux swap | Activated on boot via `/etc/fstab` |
| 3 | All remaining space | XFS | `/`, including `/home` |

## Install

Boot a current **x86_64 Arch Linux ISO in UEFI mode** with Secure Boot disabled. You'll need internet access, a disk of at least 20 GiB, and an NVIDIA GPU supported by `nvidia-open` (Turing or newer).

From the ISO's root shell, download the installer, review it with `less` (press `q` to quit), then run it:

```bash
curl -fO https://haider-iqz.github.io/arch-ez/i
less i
bash i
```

The `O` in `-fO` is a capital letter. GitHub Pages generates `i` from [install.sh](https://github.com/haider-IQZ/arch-ez/blob/main/install.sh) on each push to `main`.

Enter a username, password and hostname. Check the disk model, serial number and size before entering the **whole device path** (e.g. `/dev/nvme0n1`, not `/dev/nvme0n1p1`). The installer refuses disks with mounted partitions or active swap and stops if `/mnt` is in use. It asks you to type `ERASE` followed by the exact disk path before partitioning.

## First boot

Remove the ISO and boot from the installed disk. **Ly** starts on TTY1. Select **Hyprland** (not the UWSM entry) and sign in with your new account. Ly remembers your selection. Use `sudo` for administration; direct root login is locked.

With Hyprland's default bindings, **Super + Q** opens Kitty and **Super + R** opens the launcher. Search for Ghostty there or run `ghostty` in Kitty.

If Ly doesn't appear, press **Ctrl + Alt + F2**, log in and check `journalctl -b -u ly@tty1.service`. You can also start Hyprland from that console with `start-hyprland`.

## Included

- Hyprland, Hyprlauncher, XWayland and the Hyprland desktop portal
- PipeWire with ALSA and PulseAudio support, plus WirePlumber
- NVIDIA open kernel modules, NVIDIA utilities, settings and EGL Wayland
- Vim, Git, Kitty, Ghostty and `base-devel`
- GRUB, NetworkManager, Linux firmware and CPU-specific Intel or AMD microcode
- `Asia/Baghdad` timezone, `en_US.UTF-8` locale and US console keymap

Use at your own risk. No warranty.
