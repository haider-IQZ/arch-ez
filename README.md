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

From the ISO's root shell:

```bash
curl -fO https://haider-iqz.github.io/arch-ez/i && bash i
```

Enter your username, password and hostname (Enter for `arch`). Pick a disk by number. Confirm with `y` to erase it, or press Enter to cancel.

If an older installer failed mounting `/mnt` **after formatting but before `pacstrap`**, download the current script and use `bash i --resume /dev/vda` (replace `/dev/vda` with your target disk). This skips partitioning and formatting. Don't use it on an existing installation.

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
