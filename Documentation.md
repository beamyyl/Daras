# Daras Documentation

### Requirements

- Booted from the Artix live ISO.
- Clone the install script.
- Run as root.
- The target drive must be partitioned and mounted under `/mnt` before the script starts.

### Mounting

*Assuming /dev/sda is your disk, and that you already made the partitions via `cfdisk`*

UEFI:

```bash
mount /dev/sda2 /mnt
mkdir -p /mnt/boot/efi
mount /dev/sda1 /mnt/boot/efi
swapon /dev/sda3
```

BIOS:

```bash
mount /dev/sda1 /mnt
swapon /dev/sda2
```

### Fetching the repo and Running the installer

```bash
pacman -Sy git --noconfirm
git clone https://github.com/beamyyl/daras
cd daras
sudo ./daras-install.sh
```

### What the installer asks

1. **Configuration mode**:
   - *Existing*: uses `daras.conf` in the same directory as the installer.
   - *Template*: writes `/tmp/daras-template.conf` and opens it in `nano` or `vim`. Edit it, then the installer continues (for other editors, sed either nano or vim from the installer with your wanted editor).
2. **Root password**: set inside the chroot after the install finishes.

### What the installer does

1. Runs `basestrap` with the system packages and the chosen init system.
2. Generates `fstab`, sets up the bootloader, and writes the in-chroot setup script.
3. Copies the repository to `/mnt/daras`, then enters the chroot.
4. Enables the `multilib ` `extra` and `daras` repositories and installs `daras-apk` from `[daras]`.
5. Runs `apk sync` once inside the chroot to apply the manifest.
6. Runs the `[1cmd]` command once (see below).
7. Cleans up and unmounts `/mnt`.

## Manifest (`daras.conf`)

The manifest lives at `/etc/daras/daras.conf` on the installed system. `apk` reads it by default. Use `--path` to read a different file.


## Dualbooting
If you want to dualboot Daras with another operating system you can freely do that by making a partition alongside your current OS and mounting that instead.
After installation, you can use `os-prober` to add your other OS to GRUB. You just need to:
- Run `echo 'GRUB_DISABLE_OS_PROBER=false' | sudo tee -a /etc/default/grub`
- Add `os-release` to `[system]`'s `pkgs` line

### Syntax

- Sections are written as `[name]`.
- Lists are written as `{ item1 item2 }`. Items can be separated by spaces or commas.
- `#` starts a comment, and everything after it on that line is ignored.

### Sections

#### `[system]`

| Key | Value | Description |
|---|---|---|
| `init` | `openrc` or `dinit` | Init system. Chosen at install time. Changing it later means reinstalling.* |
| `pkgs` | list | Kernel and base packages, such as `linux-zen linux-zen-headers base base-devel`. |

*while you can change the init, it isn't recommended nor documented.

#### `[bootmgr]`

| Key | Value | Description |
|---|---|---|
| `pkgs` | list | Bootloader packages, such as `grub efibootmgr`. |
| `cmdline_linux` | string | Sets `GRUB_CMDLINE_LINUX_DEFAULT`. If omitted, the default is `loglevel=3 quiet`. |

#### `[desktop]`

| Key | Value | Description |
|---|---|---|
| `metapkgs` | list | Desktop environment metapackages, such as `plasma` or `gnome`. Only valid in this section. |
| `pkgs` | list | Desktop applications, such as `konsole dolphin`. |

#### `[packages]`

| Key | Value | Description |
|---|---|---|
| `pkgs` | list | General packages. |
| `blacklist` | list | Packages that must not be installed. Only valid in this section. If one is installed, `apk` removes it. |

#### `[fonts]`, `[drivers]`, and other package sections

Any section that has a `pkgs` key installs those packages. Use this for groups such as fonts or GPU drivers.

#### `[services]`

| Key | Value | Description |
|---|---|---|
| `pkgs` | list | Service packages for the init system. Each name is installed as `<name>-<init>`, so `dbus` becomes `dbus-openrc` or `dbus-dinit`. |
| `enabled` | list | Services to enable at boot. |

Names in `enabled` are the service names for the init system.
(for the turnstile service: on OpenRC, the service that you must add to the `enabled` list is `turnstile`, while on dinit it is `turnstiled`).

#### `[sudo]`

| Key | Value | Description |
|---|---|---|
| `wheel` | `allowed` or `allowed no_sudo_password` | Writes `/etc/sudoers.d/wheel` for the `wheel` group. |

If the `[sudo]` section is missing, `apk` removes `/etc/sudoers.d/wheel`. To use `doas` instead, remove this section, put `sudo` in `blacklist`, and configure `doas` by editing `/etc/doas.conf` or via `[1cmd]` for future installs.
For other sudo configurations, use `visudo`.

#### `[hostname]`

| Key | Value | Description |
|---|---|---|
| `hostname` | string | System hostname. Default: `daras`. |

#### `[timezone]`

| Key | Value | Description |
|---|---|---|
| `timezone` | e.g. `Europe/Amsterdam` | Sets `/etc/localtime`. Default: `UTC`. |
| `locale` | e.g. `en_US.UTF-8` | Sets the system locale. Default: `en_US.UTF-8`. |

#### `[user:<name>]`

Creates a user. Repeat the section for each user.

| Key | Value | Description |
|---|---|---|
| `groups` | list | Supplementary groups, such as `wheel audio video input`. |
| `shell` | path | Login shell, such as `/usr/bin/fish`. |

#### `[user-services]`

Lists user-level services for each user.

```ini
[user-services]
beamy = { pipewire wireplumber pipewire-pulse }
```

#### `[1cmd]`

| Key | Value | Description |
|---|---|---|
| `sh` | string | Shell command run once, inside the chroot, during installation. |

The command runs once. A marker file at `/var/lib/daras/1cmd.done` stops it from running again. It does not run during `apk sync`.

### Example configuration file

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
#blacklist = { }

[services]
pkgs = { dbus networkmanager cronie turnstile sddm }
enabled = { dbus elogind NetworkManager cronie turnstile sddm }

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

## `apk` (The Daras Declarative System Sync Tool)

`apk` reads the manifest (which by default is at `/etc/daras/daras.conf`) and makes the system match it. It is installed as `/usr/bin/apk`.

### Usage

```bash
sudo apk sync OR `apk`
sudo apk check
sudo apk sync --path /path/to/custom.conf
sudo apk sync --always-yes
```

### Updating apk

In case there are new updates to `apk`, the logs of `apk sync` will tell you exactly what has changed in the new update. In case you miss it, you can always find manifest changes in the example templates above and add them to your own manifest (if you want to use them).

| Option | Description |
|---|---|
| `sync` | Runs `pacman -Syu`, then applies the manifest. This is the default option. |
| `check` | Reports differences from the manifest and changes nothing. Exits with status 1 if anything differs. |
| `-p`, `--path <file>` | Reads a different manifest file. |
| `-c`, `--check` | Same as `check`. |
| `--always-yes` | Answers yes to package-conflict removal prompts. |
| `-h`, `--help` | Shows usage. |

`apk` re-runs itself with `sudo` if it isn't already root.

### What `apk` reconciles

- **Packages**: installs declared packages and groups that are missing, and removes packages that were removed from the manifest or are in `blacklist`.
- **Services**: enables and disables services for OpenRC (`rc-update`) or dinit (`/etc/dinit.d/boot.d/`).
- **Users**: creates users declared in `[user:<name>]`, sets their shells and groups, and enables their user services.
- **System settings**: hostname, timezone, locale, the `wheel` sudo rule, and `GRUB_CMDLINE_LINUX_DEFAULT`. When the kernel cmdline changes, `grub.cfg` is regenerated.

`apk` keeps its state in `/var/lib/apk`. This is how it knows what it changed last time.

## Troubleshooting

| Problem | Fix |
|---|---|
| `'basestrap' not found` | You are not on the Artix live ISO. Boot from it. |
| `/mnt is not mounted` | Mount the root partition on `/mnt` before running the installer. |
| `/mnt/boot/efi is not mounted` | On UEFI, mount the EFI partition on `/mnt/boot/efi`. |
| `apk must run as root` | Run it with `sudo`. |
| `Manifest '...' not found` | Check the path, or pass the right one with `--path`. |
| `Unknown package/group target(s)` | A name in the manifest doesn't exist in the repositories. Fix the spelling. |
| `metapkgs is only valid in [desktop]` | Move `metapkgs` into the `[desktop]` section. |
| `blacklist is only valid in [packages]` | Move `blacklist` into the `[packages]` section. |
| `--sync is no longer an APK command` | Use `apk sync`. |


## Drivers

The `[drivers]` section uses the same `pkgs` key as any other package section, so you list the packages you need and `apk` installs them.

#### Package types

| Package | What it provides |
|---|---|
| `mesa`, `lib32-mesa` | Open-source OpenGL drivers. The `lib32-` version is for 32-bit applications. |
| `vulkan-<gpu>`, `lib32-vulkan-<gpu>` | Vulkan driver for that GPU. |
| `libva-<gpu>-driver`, `intel-media-driver` | Hardware video decoding and encoding. |
| `xf86-video-<gpu>` | Older X.org driver for that GPU. |
| `intel-ucode`, `amd-ucode` | CPU microcode updates. They're not GPU drivers, but you can list them here. |

Here are some example driver configurations:

#### Intel

```ini
[drivers]
pkgs = { vulkan-intel lib32-vulkan-intel libva-intel-driver lib32-libva-intel-driver intel-media-driver intel-ucode mesa }
```

#### AMD

```ini
[drivers]
pkgs = { vulkan-radeon lib32-vulkan-radeon xf86-video-amdgpu amd-ucode lib32-mesa mesa }
```

#### NVIDIA (open-source nouveau driver)

```ini
[drivers]
pkgs = { vulkan-nouveau lib32-vulkan-nouveau xf86-video-nouveau mesa lib32-mesa }
```

#### NVIDIA (proprietary driver)

If you are using any other kernel than `linux` (like `linux-zen` or `linux-lts`), you must append `-dkms` after the selected driver and add `linux-TYPE-headers` to `[system]`.

### For newer GPU's (GTX 16-series and above):

```ini
[drivers]
pkgs = { nvidia-open }
```

### For older GPU's (580xx branch; GTX 10-series to GTX 750):

```ini
[drivers]
pkgs = { nvidia-580xx }
```

### For even older GPU's, you will have to use the AUR and install nvidia-470xx-dkms manually.


#### All open-source drivers

This is the list from the installer's commented example. It covers Intel, AMD, and nouveau in one place. Remove what you don't need.

```ini
[drivers]
pkgs = { vulkan-intel xf86-video-intel libva-intel-driver intel-media-driver lib32-libva-intel-driver lib32-vulkan-intel xf86-video-amdgpu vulkan-radeon amd-ucode lib32-vulkan-radeon lib32-mesa vulkan-nouveau lib32-vulkan-nouveau xf86-video-nouveau mesa intel-ucode }
```

#### Choosing a driver set

- Only list the drivers for the GPU in your machine. Installing drivers for GPUs you don't have adds packages for no reason.
- Install the `lib32-` packages if you run 32-bit games or applications, for example through Steam.
- Use `apk check` after editing the section to see what would be installed or removed. After, install them via `apk sync`!

## Plymouth
If you want to have a boot animation, you need to:
- Add `plymouth` to any `pkgs` line
- Add `splash` to `cmdline_linux`
- Clone [https://github.com/beamyyl/plymouth-distro](https://github.com/beamyyl/plymouth-distro-theme)
After this, you can just run `./plymouth-distro-theme` inside the `plymouth-distro-theme` folder and reboot.
If and only if you are using a display-manager, you can disable the `plymouth-quit` service via `rc-update del plymouth-quit` or `dinitctl disable plymouth-quit` for a smooth transition to your login manager.
(this service is here, because on tty-only systems your system wouldn't stop showing plymouth, making tty logging in impossible)
