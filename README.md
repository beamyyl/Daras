# Daras Linux

**Daras Linux** is an Artix-based declarative and reproducible distribution that supports both OpenRC and dinit.
(Daras = **D**eclarative **a**nd **r**eproducible **a**rtix **s**ystem)

The installer bootstraps the base system using `basestrap`, configures init systems, and installs `apk`, which is the custom **Daras Declarative System Sync Tool** (to not be confused with Alpine's `apk`).

---

## Features

- **Multi-Init Support**: Supports `OpenRC` and `dinit` (managed by apk).
- **Declarative System Wrapper (`apk`)**: Built-in system management engine driven by the `/etc/daras/daras.conf` configuration file.
- **System Reconciliation**: `apk` automatically syncs installed packages, package blacklists, system services, users, user groups, shells, and user-level init services.
- **Custom post-install cmdline**: The manifest has a `[1cmd]` section, where you can add any sort of command to be executed before booting in the actual system.
- **Package Blacklisting**: Users can explicitly prevent unwanted packages from remaining installed.
- **Custom Manifest Paths**: `apk --path` allows users to specify an alternative configuration file.

---

## File Structure & Requirements

### Pre-installation Requirements
The installation script must be run from an **Artix Live ISO**. 

---

## Installation Guide
### Step 1: Partition and Mount Target Drives
Before executing the script, manually partition your drive and mount target file systems under `/mnt`.

#### UEFI System Example:
```bash
mount /dev/sda2 /mnt             # Root partition
mkdir -p /mnt/boot/efi
mount /dev/sda1 /mnt/boot/efi    # EFI system partition
swapon /dev/sda3                 # Swap partition (optional)
```

#### BIOS System Example:
```bash
mount /dev/sda1 /mnt             # Root partition
swapon /dev/sda2                 # Swap partition (optional)
```

### Step 2: Downloading and Running the Installer
You have to install git (by running `pacman -Sy git`), then clone the repository by running `git clone https://github.com/beamyyl/daras`, go in it by running `cd daras`. Execute the install script with root privileges:
```bash
chmod +x daras-install.sh
sudo ./daras-install.sh
```

### Step 3: Interactive Wizard Options
1. **Boot Mode Selection**: Select `1` for UEFI or `2` for BIOS.
2. **Configuration Mode**:
   - **Existing**: Uses `daras.conf` present in the current working directory.
   - **Template**: Generates `/tmp/daras-template.conf` and opens `nano` or `vim` for editing prior to installation.
3. **Root Password**: You will be prompted to set the root password inside the chroot after completion.

---

## Declarative Configuration (`daras.conf`)

The system configuration is defined in `/etc/daras/daras.conf` (or passed to the installer). Below are two examples of the manifest template:

```ini
[system]
pkgs = { linux-zen linux-zen-headers linux-firmware sof-firmware base base-devel }
init = openrc

[bootmgr]
pkgs = { grub efibootmgr }
cmdline_linux = "loglevel=3 quiet"

[desktop]
metapkgs = { plasma }
pkgs = { konsole dolphin }

[packages]
pkgs = { sudo neovim git fastfetch fish }
blacklist = { geocode-glib-common }

[fonts]
pkgs = { ttf-iosevka-nerd }

[services]
pkgs = { dbus networkmanager cronie turnstile sddm }
enabled = { dbus elogind NetworkManager cronie turnstile sddm }

[drivers]
pkgs = { vulkan-intel lib32-vulkan-intel libva-intel-driver lib32-libva-intel-driver intel-media-driver intel-ucode mesa }

[sudo]
wheel = allowed no_sudo_password

[hostname]
hostname = daras

[timezone]
timezone = UTC
locale = en_US.UTF-8

[user:beamy]
groups = { wheel audio video input }
shell = /usr/bin/fish

[user-services]
beamy = { pipewire wireplumber pipewire-pulse }
```

```ini
[system]
pkgs = { linux-lts linux-lts-headers linux-firmware sof-firmware base base-devel plymouth }
init = dinit

[bootmgr]
pkgs = { grub efibootmgr }
cmdline_linux = "loglevel=3 quiet splash"

[desktop]
metapkgs = { gnome }
pkgs = { ptyxis }

[packages]
pkgs = { opendoas neovim }
blacklist = { sudo gnome-calendar gnome-maps gnome-contacts gnome-font-viewer gnome-characters epiphany }

[fonts]
pkgs = { ttf-adwaitamono-nerd }

[services]
pkgs = { dbus networkmanager cronie turnstile pipewire wireplumber pipewire-pulse gdm }
enabled = { dbus elogind NetworkManager cronie turnstiled gdm }

[drivers]
pkgs = { vulkan-nouveau lib32-vulkan-nouveau xf86-video-nouveau mesa lib32-mesa }

[hostname]
hostname = daras

[timezone]
timezone = Europe/Amsterdam
locale = en_US.UTF-8

[1cmd]
sh = "passwd alice && echo 'permit nopass :wheel' > /etc/doas.conf"

[user:alice]
groups = { wheel audio video input }
shell = /bin/bash
[user-services]
alice = { pipewire wireplumber pipewire-pulse }
```

---

## Daras Package Sync Tool (`apk`)

`apk` is the declarative system manager installed to `/usr/bin/apk`. It parses `/etc/daras/daras.conf` and reconciles current system state with desired manifest declarations.

### Usage

```bash
# Perform system update and reconcile state (default)
sudo apk sync

# Check state differences without making changes
sudo apk check

# Specify an alternate manifest path
sudo apk sync --path /path/to/custom.conf

# Answer with Y instead of N in a y/N conflict situation:
sudo apk sync --always-yes
```

### Key Functions of `apk`
1. **Package Management**:
   - Automatically installs missing packages declared in the manifest.
   - Removes installed packages that are omitted from the manifest or listed in `blacklist`.
2. **Init System and Their Services**:
   - Manages both **OpenRC** and **dinit**, including their service runlevels for **OpenRC** (`rc-update`) or service symlinks for **dinit** (`/etc/dinit.d/boot.d/`).
3. **User Account Lifecycle**:
   - Creates users declared via `[user:username]` with specified shells and supplementary group memberships.
   - Provisions user-level init services listed under `[user-services]`.
4. **System Settings**:
   - Enforces hostname in `/etc/hostname` and `/etc/hosts`.
   - Updates target timezone symlinks in `/etc/localtime`.
   - Generates and sets the system locale (`/etc/locale.gen`, `/etc/locale.conf`).
   - Manages `GRUB_CMDLINE_LINUX_DEFAULT` and regenerates `grub.cfg` when it changes.
   - Controls `/etc/sudoers.d/wheel` privileges based on `[sudo]` configuration (not forced to use sudo).
   - Lets you run a set of commands right after the installation (before reboot) with `[1cmd]`.

---

## Use of AI in the project

Some parts of the project, particularly gdmpatch.sh and the whole installer customization and appearance, were heavily AI-assisted. I openly acknowledge this rather than presenting all of the code as entirely human-written.
All AI-assisted code is reviewed, adapted and tested where applicable before being included in the project.
The overall project direction, design decisions, configuration format, and final implementation choices are still made by a human.

## License

Distributed under the GPL-3.0 License. See `LICENSE` for more information.
