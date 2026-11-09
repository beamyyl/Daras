# Daras Linux
https://raw.githubusercontent.com/beamyyl/Daras/refs/heads/main/others/daras.svg?token=GHSAT0AAAAAAEKKAZEQQAM3U7JEAPEIKH6E2XSF6LQ

**Daras Linux** is an Artix-based declarative and reproducible distribution that supports both OpenRC and dinit.
(Daras = **D**eclarative **a**nd **r**eproducible **a**rtix **s**ystem)

The installer bootstraps the base system using `basestrap`, configures init systems, and installs `apk`, which is the custom **Daras Declarative Package Sync Tool**.
-# (to not be confused with Alpine's `apk`)

---

## Features

- **Multi-Init Support**: Supports `OpenRC` and `dinit`.
- **Declarative System Wrapper (`apk`)**: Built-in system management engine driven by the `/etc/daras/daras.conf` configuration file.
- **System Reconciliation**: `apk` automatically syncs installed packages, package blacklists, system services, users, user groups, shells, and user-level init services.
- **Custom Repository Integration**: Includes pre-configured access to the `[daras]` custom pacman repository.

---

## File Structure & Requirements

### Pre-installation Requirements
The installation script must be run from an **Artix Live ISO**. Once booted,  Also, you must format your partitions before starting the installer (root must be mounted to `/mnt`, EFI-partition (for efi systems) to `/mnt/boot/efi`). 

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

### Step 2: Grabbing and running the installer
You have to install git (by running `pacman -Sy git`), then clone the repository by running `git clone https://github.com/beamyyl/daras`, go in it by running `cd daras`. Execute the install script with root privileges:
```bash
chmod +x daras-install.sh
sudo ./daras-install.sh
```

### Step 3: Interactive Wizard Options
1. **Boot Mode Selection**: Select `1` for UEFI or `2` for BIOS.
2. **Init System Selection**: Select `1` for OpenRC or `2` for dinit.
3. **Configuration Mode**:
   - **Existing**: Uses `daras.conf` present in the current working directory.
   - **Template**: Generates `/tmp/daras-template.conf` and opens `nano` or `vim` for editing prior to installation.
4. **Root Password**: You will be prompted to set the root password inside the chroot after completion.

---

## Declarative Configuration (`daras.conf`)

The system configuration is defined in `/etc/daras/daras.conf` (or passed to the installer). Below is an example manifest template:

```toml
[kernel]
pkgs = { linux linux-firmware sof-firmware base base-devel }

[bootmgr]
pkgs = { grub efibootmgr }

[desktop]
metapkgs = { }
pkgs = { }

[packages]
pkgs = { sudo neovim git fastfetch }
blacklist = { geocode-glib-common }

[fonts]
pkgs = { ttf-iosevka-nerd ttf-adwaitamono-nerd }

[services]
pkgs = { dbus networkmanager cronie turnstile }
enabled = { dbus elogind NetworkManager cronie turnstile }

[drivers]
pkgs = { vulkan-intel mesa }

[sudo]
wheel = allowed no_sudo_password

[hostname]
hostname = daras

[timezone]
timezone = UTC

[user:beamy]
groups = { wheel audio video input }
shell = /bin/bash

[user-services]
beamy = { pipewire wireplumber pipewire-pulse }

init = openrc
```

---

## Daras Package Sync Tool (`apk`)

`apk` is the declarative state manager installed to `/usr/bin/apk`. It parses `/etc/daras/daras.conf` and reconciles current system state with desired manifest declarations.

### Usage

```bash
# Perform system update and reconcile state (default)
sudo apk sync

# Check state differences without making changes
sudo apk check

# Specify an alternate manifest path
sudo apk sync --path /path/to/custom.conf
```

### Key Functions of `apk`
1. **Package Management**:
   - Automatically installs missing packages declared in the manifest.
   - Removes installed packages that are omitted from the manifest or listed in `blacklist`.
2. **Init System Services**:
   - Manages service runlevels for **OpenRC** (`rc-update`) or service symlinks for **dinit** (`/etc/dinit.d/boot.d/`).
3. **User Account Lifecycle**:
   - Creates users declared via `[user:username]` with specified shells and supplementary group memberships.
   - Provisions user-level init services listed under `[user-services]`.
4. **System Settings**:
   - Enforces hostname in `/etc/hostname` and `/etc/hosts`.
   - Updates target timezone symlinks in `/etc/localtime`.
   - Controls `/etc/sudoers.d/wheel` privileges based on `[sudo]` configuration.

---

## License

Distributed under the GPL-3.0 License. See `LICENSE` for more information.
