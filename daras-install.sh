#!/bin/bash
set -e

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
die()   { echo -e "${RED}[FAIL]${NC}  $*"; exit 1; }
ask()   { echo -e "${CYAN}[INPUT]${NC} $*"; }

for cmd in basestrap fstabgen artix-chroot; do
    command -v "$cmd" &>/dev/null || die "'$cmd' not found. Are you booted from the Artix live ISO?"
done

clear
echo ""
echo -e "${CYAN}============================================================${NC}"
echo -e "${CYAN}=                    DARAS INSTALLER                       =${NC}"
echo -e "${CYAN}============================================================${NC}"
echo ""
info "This script will install Daras to /mnt."
info "Your partitions must be formatted and mounted BEFORE continuing."
echo ""
echo "  Mount commands (UEFI):"
echo ""
echo "    mount /dev/sdaR /mnt"
echo "    mkdir -p /mnt/boot/efi"
echo "    mount /dev/sdaB /mnt/boot/efi"
echo "    swapon /dev/sdaX"
echo ""
echo "  Mount commands (BIOS):"
echo ""
echo "    mount /dev/sdaR /mnt"
echo "    swapon /dev/sdaX"
echo ""
warn "If your partitions are NOT yet mounted, press Ctrl+C now,"
warn "mount them, then re-run this script."
echo ""
read -rp "  Press ENTER once your partitions are mounted..."
echo ""

mountpoint -q /mnt || die "/mnt is not mounted."
info "Root mount point verified."
echo ""

info "============================================================"
info " FIRMWARE DETECTION"
info "============================================================"
echo ""

if [ -d /sys/firmware/efi ]; then
    BOOT_MODE="uefi"
    info "UEFI firmware detected."
    mountpoint -q /mnt/boot/efi || die "/mnt/boot/efi is not mounted. Mount your EFI System Partition and re-run."
    info "EFI mount point verified."
else
    BOOT_MODE="bios"
    info "BIOS firmware detected."
    echo ""
    while true; do
        ask "Enter the disk (not a partition) to install GRUB to (e.g. /dev/sda, /dev/vda)."
        read -rp "  Install disk: " GRUB_DISK
        if [ -b "$GRUB_DISK" ] && [ "$(lsblk -dnro TYPE "$GRUB_DISK" 2>/dev/null)" = "disk" ]; then
            break
        fi
        warn "Invalid disk. Please enter a whole block device."
    done
    info "GRUB will be installed to: $GRUB_DISK"
fi

echo ""
info "Selected firmware mode: $BOOT_MODE"
echo ""

info "============================================================"
info " SYSTEM CONFIGURATION"
info "============================================================"
echo ""

while true; do
    ask "Do you want to use an existing configuration, or manually edit a template before the installer?"
    ask "  1) Existing  (uses daras.conf sitting next to this script, unmodified)"
    ask "  2) Template  (open a starting manifest in an editor before continuing)"
    read -rp "  Choice [1/2]: " CONFIG_CHOICE
    case "$CONFIG_CHOICE" in
        1) CONFIG_MODE="existing"; break ;;
        2) CONFIG_MODE="template"; break ;;
        *) warn "Invalid choice. Enter 1 or 2." ;;
    esac
done
echo ""

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EDITOR_CHOICE=""
SYSTEM_PKGS="linux linux-firmware sof-firmware base base-devel"
    if [ "$CONFIG_MODE" = "existing" ]; then
        MANIFEST_SOURCE="$SCRIPT_DIR/daras.conf"
        [ -f "$MANIFEST_SOURCE" ] || die "No daras.conf found next to this script at '$MANIFEST_SOURCE'. Place one there, or choose Template instead."

        if ! grep -q '^\[system\]$' "$MANIFEST_SOURCE"; then
        sed -i 's/^\[kernel\]$/[system]/' "$MANIFEST_SOURCE"
    fi
    if ! grep -q '^\[system\]$' "$MANIFEST_SOURCE"; then
        die "Existing manifest is missing [system]."
    fi
    info "Using existing configuration: $MANIFEST_SOURCE"
else
    MANIFEST_SOURCE="/tmp/daras-template.conf"

    while true; do
        ask "Which editor would you like to use?"
        ask "  1) nano"
        ask "  2) vim"
        read -rp "  Choice [1/2]: " EDITOR_PICK
        case "$EDITOR_PICK" in
            1) EDITOR_CHOICE="nano"; break ;;
            2) EDITOR_CHOICE="vim"; break ;;
            *) warn "Invalid choice. Enter 1 or 2." ;;
        esac
    done
    echo ""

    info "Installing $EDITOR_CHOICE so you can edit the manifest..."
    pacman -Sy --noconfirm nano vim glibc

    BOOTMGR_PKGS="grub"
    if [ "$BOOT_MODE" = "uefi" ]; then
        BOOTMGR_PKGS="grub efibootmgr"
    fi

    SERVICE_PKGS="dbus networkmanager cronie turnstile"
    ENABLED_SERVICES="dbus elogind NetworkManager cronie turnstiled"

    cat > "$MANIFEST_SOURCE" <<EOF
[system]
pkgs = { $SYSTEM_PKGS }
init = dinit
# Do NOT change the init line. If you wish to change the init-system, reinstall.

[bootmgr]
pkgs = { $BOOTMGR_PKGS }
# cmdline_linux = "loglevel=3 quiet"
# Sets GRUB_CMDLINE_LINUX_DEFAULT. Leave it commented to not manage it.

[desktop]
metapkgs = { }
pkgs = { }
# Inside of 'metapkgs', you should add a desktop environment (ex: plasma). 'pkgs' is mostly for apps like 'dolphin konsole...', but you can still add anything you'd like!

[packages]
pkgs = { sudo neovim }
# blacklist = { }

[fonts]
pkgs = { ttf-iosevka-nerd ttf-adwaitamono-nerd }

[services]
# pkgs = { $SERVICE_PKGS pipewire wireplumber pipewire-pulse }
pkgs = { $SERVICE_PKGS }
# The 'turnstile' package in the enabled section differs from openrc to dinit. On openrc, the service is 'turnstile'. On dinit, the service is 'turnstiled'.
enabled = { $ENABLED_SERVICES }

[drivers]
pkgs = { }
# Or all opensource drivers:
# pkgs = { vulkan-intel xf86-video-intel libva-intel-driver intel-media-driver lib32-libva-intel-driver lib32-vulkan-intel xf86-video-amdgpu vulkan-radeon amd-ucode lib32-vulkan-radeon lib32-mesa vulkan-nouveau lib32-vulkan-nouveau xf86-video-nouveau mesa intel-ucode  }

[sudo]
# wheel = allowed
# wheel = allowed no_sudo_password
# If you wish to use doas / others, comment/delete the whole sudo section, remove it from [packages] and add it to blacklist. The doas package is 'opendoas' and the doas configuration *must be edited manually*. For other sudo configurations, use 'visudo'.

[hostname]
hostname = daras

[timezone]
# timezone = Europe/Amsterdam
# locale = en_US.UTF-8

# [1cmd]
# sh = "your-command-here"
# This lets you run a set of commands during installation. For example, you can make 'sh = "passwd beamy"', and many more, like setting up /etc/doas.conf automatically.

# [user:beamy]
# groups = { wheel audio video input }
# shell = /bin/bash
# [user-services]
# beamy = { pipewire wireplumber pipewire-pulse }
EOF

    info "Opening $MANIFEST_SOURCE in $EDITOR_CHOICE. Save and quit when you're done."
    read -rp "  Press ENTER to open the editor..."
    "$EDITOR_CHOICE" "$MANIFEST_SOURCE"
fi

INIT_SYSTEM="$(awk '/^\[system\]/{f=1; next} /^\[/{f=0} f && /^[[:space:]]*init[[:space:]]*=/ {sub(/^[^=]*=[[:space:]]*/, ""); print; exit}' "$MANIFEST_SOURCE")"
case "$INIT_SYSTEM" in
    openrc|dinit)
        ;;
    "")
        die "Missing init setting in [system]. Add 'init = openrc' or 'init = dinit' to the manifest."
        ;;
    *)
        die "Invalid init system '$INIT_SYSTEM' in [system]. Use 'openrc' or 'dinit'."
        ;;
esac
SYSTEM_PKGS="$(awk '/^\[system\]/{f=1; next} /^\[/{f=0} f' "$MANIFEST_SOURCE" | grep -m1 'pkgs' | sed -E 's/.*\{(.*)\}.*/\1/' | xargs)"

if [ -z "$SYSTEM_PKGS" ]; then
    warn "No packages found in [system]. Using linux linux-firmware sof-firmware base base-devel"
    SYSTEM_PKGS="linux linux-firmware sof-firmware base base-devel"
fi

NEW_HOSTNAME="$(awk '/^\[hostname\]/{f=1; next} /^\[/{f=0} f && /^[[:space:]]*hostname[[:space:]]*=/ {sub(/^[^=]*=[[:space:]]*/, ""); print; exit}' "$MANIFEST_SOURCE")"
if [ -z "$NEW_HOSTNAME" ]; then
    NEW_HOSTNAME="daras"
fi

info "Configuration summary:"
echo "   Boot mode : $BOOT_MODE"
echo "   Init      : $INIT_SYSTEM"
echo "   Hostname  : $NEW_HOSTNAME"
echo "   Config    : $CONFIG_MODE"
echo "   System    : $SYSTEM_PKGS"
echo ""
read -rp "  Press ENTER to continue..."
echo ""

info "============================================================"
info " BASE INSTALL"
info "============================================================"
echo ""

info "Installing $SYSTEM_PKGS and $INIT_SYSTEM..."
basestrap /mnt $SYSTEM_PKGS "${INIT_SYSTEM}" "elogind-${INIT_SYSTEM}"

info "Copying the manifest into the target..."
mkdir -p /mnt/etc/daras
cp "$MANIFEST_SOURCE" /mnt/etc/daras/daras.conf

info "============================================================"
info " FSTAB"
info "============================================================"

info "Generating /etc/fstab..."
fstabgen -U /mnt > /mnt/etc/fstab
info "fstab contents:"
cat /mnt/etc/fstab
echo ""

info "============================================================"
info " WRITING IN-CHROOT SCRIPT"
info "============================================================"

cat > /mnt/root/chroot-install.sh <<CHROOT_EOF
#!/bin/bash
set -e

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "\${GREEN}[CHROOT]\${NC}  \$*"; }
warn()  { echo -e "\${YELLOW}[CHROOT]\${NC}  \$*"; }

BOOT_MODE="${BOOT_MODE}"
INIT_SYSTEM="${INIT_SYSTEM}"
NEW_HOSTNAME="${NEW_HOSTNAME}"
GRUB_DISK="${GRUB_DISK}"
CONFIG_MODE="${CONFIG_MODE}"

cd /daras
hwclock --systohc
pacman -Sy --noconfirm

echo "\${NEW_HOSTNAME}" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   \${NEW_HOSTNAME}.localdomain \${NEW_HOSTNAME}
EOF

info "Enabling multilib support..."
pacman -S --noconfirm artix-archlinux-support
pacman-key --populate archlinux

if ! grep -q '^\[multilib\]\$' /etc/pacman.conf; then
    cat >> /etc/pacman.conf <<'MULTILIB_EOF'

[multilib]
Include = /etc/pacman.d/mirrorlist-arch

[extra]
Include = /etc/pacman.d/mirrorlist-arch
MULTILIB_EOF
fi
if ! grep -q '^\[daras\]$' /etc/pacman.conf; then
    sed -i '/^\[system\]$/i [daras]\nSigLevel = Optional TrustAll\nServer = https://raw.githubusercontent.com/beamyyl/daras-repo/main/\n' /etc/pacman.conf
fi
sed -i 's/^\s*#\?\s*ParallelDownloads.*/ParallelDownloads = 15\nILoveCandy\nColor/' /etc/pacman.conf

sed -i 's/#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf

info "Installing apk..."
cat > /usr/bin/apk <<'APK_EOF'
#!/bin/bash
# apk - Daras Declarative Package Sync Tool
# usage: apk [sync | check] [--path /path/to/manifest] [--always-yes]
set -euo pipefail

MANIFEST="/etc/daras/daras.conf"
ACTION="sync"
ALWAYS_YES=0
STATE_DIR="/var/lib/apk"
PACKAGE_STATE="\$STATE_DIR/packages.state"
SERVICE_STATE="\$STATE_DIR/services.state"
USER_STATE="\$STATE_DIR/users.state"
USER_SERVICE_STATE="\$STATE_DIR/user-services.state"
KERNEL_STATE="\$STATE_DIR/kernel.state"
BLACKLIST_STATE="\$STATE_DIR/blacklist.state"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'

if [[ "\$(id -u)" -ne 0 ]]; then
    if command -v sudo >/dev/null 2>&1; then
        exec sudo "\$0" "\$@"
    fi
    echo -e "\${RED}[FAIL]\${NC} apk must run as root."
    exit 1
fi

while [[ \$# -gt 0 ]]; do
    case "\$1" in
        sync) ACTION="sync"; shift ;;
        check|-c|--check) ACTION="check"; shift ;;
        --always-yes)
            ALWAYS_YES=1
            shift
            ;;
        --path|-p)
            [[ \$# -ge 2 ]] || { echo -e "\${RED}[FAIL]\${NC} --path requires a manifest path."; exit 1; }
            MANIFEST="\$2"
            shift 2
            ;;
        -h|--help)
            echo "Usage: apk [sync|check] [--always-yes] [--path /path/to/manifest]"
            echo "  sync          Reconcile the manifest and run pacman -Syu first (default)."
            echo "  check         Check declarative state without changing anything."
            echo "  --always-yes  Automatically accepts package-conflict removal prompts."
            exit 0
            ;;
        --sync|-s)
            echo -e "\${RED}[FAIL]\${NC} --sync is no longer an APK command. Use: apk sync"
            exit 1
            ;;
        *) echo -e "\${RED}[FAIL]\${NC} Unknown option: \$1"; exit 1 ;;
    esac
done

PACMAN_ASK_ARGS=()

if [[ "\$ALWAYS_YES" -eq 1 ]]; then
    PACMAN_ASK_ARGS+=(--ask=4)
fi

[[ -f "\$MANIFEST" ]] || { echo -e "\${RED}[FAIL]\${NC} Manifest '\$MANIFEST' not found!"; exit 1; }

mkdir -p "\$STATE_DIR"

echo -e "\${CYAN}[APK]\${NC} Reading manifest: \$MANIFEST"

if [[ "\$ACTION" == "sync" ]]; then
    echo -e "\${CYAN}[UPGRADE]\${NC} Running pacman -Syu..."
    pacman -Syu --noconfirm "\${PACMAN_ASK_ARGS[@]}"
fi

declare -a DECLARED_PKGS=()
declare -a META_PKGS=()
declare -a SERVICE_PKGS=()
declare -a ENABLED_SERVICES=()
declare -a KERNEL_PKGS_LIST=()
declare -a BLACKLIST_PKGS=()
declare -a PACKAGES_SECTION_PKGS=()
declare -A USERS=()
declare -A USER_GROUPS=()
declare -A USER_SHELLS=()
declare -A USER_SERVICES=()
WHEEL_SUDO_MODE=""
DECLARED_HOSTNAME=""
DECLARED_TIMEZONE=""
DECLARED_LOCALE=""
DECLARED_CMDLINE=""
CMDLINE_DECLARED=0
INIT=""

trim() {
    local x="\$1"
    x="\${x#"\${x%%[![:space:]]*}"}"
    x="\${x%"\${x##*[![:space:]]}"}"
    printf '%s' "\$x"
}

parse_list() {
    local body="\$1" item
    body="\${body//,/ }"
    read -ra _items <<< "\$body"
    for item in "\${_items[@]}"; do
        item="\$(trim "\$item")"
        [[ -n "\$item" ]] && printf '%s\n' "\$item"
    done
}

SECTION=""
CURRENT_USER=""

while IFS= read -r line || [[ -n "\$line" ]]; do
    line="\${line%%#*}"
    line="\$(trim "\$line")"
    [[ -z "\$line" ]] && continue

    if [[ "\$line" =~ ^\[user:([^]]+)\]\$ ]]; then
        CURRENT_USER="\${BASH_REMATCH[1]}"
        SECTION="user"
        USERS["\$CURRENT_USER"]=1
        continue
    fi

    if [[ "\$line" =~ ^\[([^]]+)\]\$ ]]; then
        SECTION="\${BASH_REMATCH[1]}"
        CURRENT_USER=""
        continue
    fi

    if [[ "\$SECTION" == "system" && "\$line" =~ ^init[[:space:]]*=[[:space:]]*([a-zA-Z0-9_-]+)\$ ]]; then
        INIT="\${BASH_REMATCH[1]}"
        continue
    fi

    if [[ "\$SECTION" == "user" && -n "\$CURRENT_USER" ]]; then
        if [[ "\$line" =~ ^groups[[:space:]]*=[[:space:]]*\{(.*)\}\$ ]]; then
            USER_GROUPS["\$CURRENT_USER"]="\${BASH_REMATCH[1]}"
            continue
        fi
        if [[ "\$line" =~ ^shell[[:space:]]*=[[:space:]]*(.*)\$ ]]; then
            USER_SHELLS["\$CURRENT_USER"]="\$(trim "\${BASH_REMATCH[1]}")"
            continue
        fi
    fi

    if [[ "\$SECTION" == "sudo" && "\$line" =~ ^wheel[[:space:]]*=[[:space:]]*(.+)\$ ]]; then
        WHEEL_SUDO_MODE="\$(trim "\${BASH_REMATCH[1]}")"
        continue
    fi

    if [[ "\$SECTION" == "hostname" && "\$line" =~ ^hostname[[:space:]]*=[[:space:]]*(.+)\$ ]]; then
        DECLARED_HOSTNAME="\$(trim "\${BASH_REMATCH[1]}")"
        continue
    fi

    if [[ "\$SECTION" == "timezone" && "\$line" =~ ^timezone[[:space:]]*=[[:space:]]*(.+)\$ ]]; then
        DECLARED_TIMEZONE="\$(trim "\${BASH_REMATCH[1]}")"
        continue
    fi

    if [[ "\$SECTION" == "timezone" && "\$line" =~ ^locale[[:space:]]*=[[:space:]]*(.+)\$ ]]; then
        DECLARED_LOCALE="\$(trim "\${BASH_REMATCH[1]}")"
        continue
    fi

    if [[ "\$SECTION" == "bootmgr" && "\$line" =~ ^cmdline_linux[[:space:]]*=(.*)\$ ]]; then
        DECLARED_CMDLINE="\$(trim "\${BASH_REMATCH[1]}")"
        DECLARED_CMDLINE="\${DECLARED_CMDLINE#\"}"
        DECLARED_CMDLINE="\${DECLARED_CMDLINE%\"}"
        CMDLINE_DECLARED=1
        continue
    fi

    if [[ "\$line" =~ ^blacklist[[:space:]]*=[[:space:]]*\{(.*)\}\$ ]]; then
        [[ "\$SECTION" == "packages" ]] || { echo -e "\${RED}[FAIL]\${NC} blacklist is only valid in [packages]."; exit 1; }
        while IFS= read -r pkg; do [[ -n "\$pkg" ]] && BLACKLIST_PKGS+=("\$pkg"); done < <(parse_list "\${BASH_REMATCH[1]}")
        continue
    fi

    if [[ "\$SECTION" == "user-services" && "\$line" =~ ^([^=]+)=[[:space:]]*\{(.*)\}\$ ]]; then
        user="\$(trim "\${BASH_REMATCH[1]}")"
        USER_SERVICES["\$user"]="\${BASH_REMATCH[2]}"
        continue
    fi

    if [[ "\$line" =~ ^metapkgs[[:space:]]*=[[:space:]]*\{(.*)\}\$ ]]; then
        [[ "\$SECTION" == "desktop" ]] || { echo -e "\${RED}[FAIL]\${NC} metapkgs is only valid in [desktop]."; exit 1; }
        while IFS= read -r pkg; do [[ -n "\$pkg" ]] && META_PKGS+=("\$pkg"); done < <(parse_list "\${BASH_REMATCH[1]}")
        continue
    fi

    if [[ "\$line" =~ ^pkgs[[:space:]]*=[[:space:]]*\{(.*)\}\$ ]]; then
        while IFS= read -r pkg; do
            [[ -z "\$pkg" ]] && continue
            if [[ "\$SECTION" == "services" ]]; then
                SERVICE_PKGS+=("\$pkg")
            else
                if [[ "\$SECTION" == "system" ]]; then KERNEL_PKGS_LIST+=("\$pkg"); fi
                if [[ "\$SECTION" == "packages" ]]; then PACKAGES_SECTION_PKGS+=("\$pkg"); fi
                DECLARED_PKGS+=("\$pkg")
            fi
        done < <(parse_list "\${BASH_REMATCH[1]}")
        continue
    fi

    if [[ "\$SECTION" == "services" && "\$line" =~ ^enabled[[:space:]]*=[[:space:]]*\{(.*)\}\$ ]]; then
        while IFS= read -r service; do
            [[ -n "\$service" ]] && ENABLED_SERVICES+=("\$service")
        done < <(parse_list "\${BASH_REMATCH[1]}")
    fi
done < "\$MANIFEST"

DEFAULT_NOTE=" (not declared, resetting to default)"
HOSTNAME_NOTE=""
TIMEZONE_NOTE=""
LOCALE_NOTE=""
CMDLINE_NOTE=""
if [[ -z "\$DECLARED_HOSTNAME" ]]; then
    DECLARED_HOSTNAME="daras"
    HOSTNAME_NOTE="\$DEFAULT_NOTE"
fi
if [[ -z "\$DECLARED_TIMEZONE" ]]; then
    DECLARED_TIMEZONE="UTC"
    TIMEZONE_NOTE="\$DEFAULT_NOTE"
fi
if [[ -z "\$DECLARED_LOCALE" ]]; then
    DECLARED_LOCALE="en_US.UTF-8"
    LOCALE_NOTE="\$DEFAULT_NOTE"
fi
if [[ "\$CMDLINE_DECLARED" == 0 ]]; then
    DECLARED_CMDLINE="loglevel=3 quiet"
    CMDLINE_DECLARED=1
    CMDLINE_NOTE="\$DEFAULT_NOTE"
fi
CURRENT_BLACKLIST_SORTED="\$(printf '%s\n' "\${BLACKLIST_PKGS[@]}" | sort)"
PREVIOUS_BLACKLIST_SORTED=""
if [[ -f "\$BLACKLIST_STATE" ]]; then
    PREVIOUS_BLACKLIST_SORTED="\$(sort "\$BLACKLIST_STATE")"
fi
BLACKLIST_CHANGED=0
if [[ "\$CURRENT_BLACKLIST_SORTED" != "\$PREVIOUS_BLACKLIST_SORTED" ]]; then
    BLACKLIST_CHANGED=1
fi
case "\$INIT" in
    openrc|dinit) ;;
    *) echo -e "\${RED}[FAIL]\${NC} Invalid init '\$INIT'."; exit 1 ;;
esac
if [[ "\$BLACKLIST_CHANGED" -eq 1 ]]; then
    for bpkg in "\${BLACKLIST_PKGS[@]}"; do
        for ppkg in "\${PACKAGES_SECTION_PKGS[@]}"; do
            if [[ "\$bpkg" == "\$ppkg" ]]; then
                echo -e "\${YELLOW}[WARN]\${NC} '\$bpkg' is declared in [packages] pkgs AND blacklist. It will not be installed."
            fi
        done
    done
fi
is_package() {
    pacman -Qq "\$1" &>/dev/null
}
is_blacklisted() {
    local pkg="\$1"
    for bpkg in "\${BLACKLIST_PKGS[@]}"; do
        [[ "\$pkg" == "\$bpkg" ]] && return 0
    done
    return 1
}
is_group() {
    pacman -Sg "\$1" &>/dev/null
}
group_members() {
    pacman -Sg "\$1" | awk '{print \$2}' | sort -u
}
declare -A desired_target_kind=()
declare -A desired_group_members=()
declare -A desired_install_pkg=()
declare -a invalid_targets=()

add_package_target() {
    local target="\$1"
    [[ -n "\$target" ]] || return
    if is_package "\$target" || pacman -Si "\$target" &>/dev/null; then
        desired_target_kind["\$target"]="package"
        desired_install_pkg["\$target"]=1
    else
        invalid_targets+=("\$target")
    fi
}
add_meta_target() {
    local target="\$1"
    [[ -n "\$target" ]] || return
    if ! is_group "\$target"; then invalid_targets+=("\$target"); return; fi
    desired_target_kind["\$target"]="group"
    desired_group_members["\$target"]="\$(group_members "\$target")"
    while IFS= read -r member; do [[ -n "\$member" ]] && desired_install_pkg["\$member"]=1; done <<< "\${desired_group_members[\$target]}"
}
for pkg in "\${DECLARED_PKGS[@]}"; do add_package_target "\$pkg"; done
for meta in "\${META_PKGS[@]}"; do add_meta_target "\$meta"; done
for pkg in "\${SERVICE_PKGS[@]}"; do
    add_package_target "\$pkg-\$INIT"
done

if [[ \${#invalid_targets[@]} -gt 0 ]]; then
    echo -e "\${RED}[FAIL]\${NC} Unknown package/group target(s):"
    printf '  ! %s\n' "\${invalid_targets[@]}"
    exit 1
fi

declare -a PREVIOUS_TARGETS=()
if [[ -f "\$PACKAGE_STATE" ]]; then
    while IFS= read -r line; do
        [[ -n "\$line" ]] && PREVIOUS_TARGETS+=("\$line")
    done < "\$PACKAGE_STATE"
fi

MISSING_TARGETS=()
MISSING_PACKAGES=()
REMOVED_TARGETS=()
REMOVED_PACKAGES=()

declare -A missing_pkg=()
for target in "\${!desired_target_kind[@]}"; do
    kind="\${desired_target_kind[\$target]}"
    if [[ "\$kind" == "group" ]]; then
        missing=0
        while IFS= read -r member; do
            [[ -n "\$member" ]] || continue
            if is_blacklisted "\$member"; then
                continue
            fi
            if ! is_package "\$member"; then
                missing=1
                missing_pkg["\$member"]=1
            fi
        done <<< "\${desired_group_members[\$target]}"
        (( missing )) && MISSING_TARGETS+=("\$target")
    else
        if ! is_package "\$target"; then
            MISSING_TARGETS+=("\$target")
            missing_pkg["\$target"]=1
        fi
    fi
done

for pkg in "\${!missing_pkg[@]}"; do
    MISSING_PACKAGES+=("\$pkg")
done

for entry in "\${PREVIOUS_TARGETS[@]}"; do
    [[ -n "\$entry" ]] || continue

    kind="package"
    target="\$entry"
    members=""
    IFS='|' read -r first second third <<< "\$entry"
    if [[ "\$first" == "package" || "\$first" == "group" ]]; then
        kind="\$first"
        target="\$second"
        members="\$third"
    fi

    if [[ -z "\${desired_target_kind[\$target]+x}" ]]; then
        REMOVED_TARGETS+=("\$target")
        if [[ "\$kind" == "group" ]]; then
            while IFS= read -r member; do
                [[ -n "\$member" ]] || continue
                if is_package "\$member"; then
                    REMOVED_PACKAGES+=("\$member")
                fi
            done < <(tr ' ' '\n' <<< "\$members")
        elif is_package "\$target"; then
            REMOVED_PACKAGES+=("\$target")
        fi
    elif [[ "\$kind" == "group" && "\${desired_target_kind[\$target]}" == "group" ]]; then
        current_members="\${desired_group_members[\$target]}"
        while IFS= read -r member; do
            [[ -n "\$member" ]] || continue
            if ! grep -qxF "\$member" <<< "\$current_members" && is_package "\$member"; then
                REMOVED_PACKAGES+=("\$member")
            fi
        done < <(tr ' ' '\n' <<< "\$members")
    fi
done

declare -A unique_removed=()
DEDUP_REMOVED_PACKAGES=()
for pkg in "\${REMOVED_PACKAGES[@]}"; do
    [[ -n "\$pkg" ]] || continue
    if [[ -z "\${unique_removed[\$pkg]+x}" ]]; then
        unique_removed["\$pkg"]=1
        DEDUP_REMOVED_PACKAGES+=("\$pkg")
    fi
done
REMOVED_PACKAGES=("\${DEDUP_REMOVED_PACKAGES[@]}")

if [[ \${#BLACKLIST_PKGS[@]} -gt 0 ]]; then
    declare -a FILTERED_MISSING_PACKAGES=()
    for pkg in "\${MISSING_PACKAGES[@]}"; do
        blacklisted=0
        for bpkg in "\${BLACKLIST_PKGS[@]}"; do
            [[ "\$pkg" == "\$bpkg" ]] && { blacklisted=1; break; }
        done
        [[ \$blacklisted -eq 0 ]] && FILTERED_MISSING_PACKAGES+=("\$pkg")
    done
    MISSING_PACKAGES=("\${FILTERED_MISSING_PACKAGES[@]}")

    for bpkg in "\${BLACKLIST_PKGS[@]}"; do
        [[ -n "\$bpkg" ]] || continue
        if is_package "\$bpkg"; then
            already=0
            for rpkg in "\${REMOVED_PACKAGES[@]}"; do [[ "\$rpkg" == "\$bpkg" ]] && { already=1; break; }; done
            [[ \$already -eq 0 ]] && REMOVED_PACKAGES+=("\$bpkg")
        fi
    done

    if [[ "\$BLACKLIST_CHANGED" -eq 1 ]]; then
        echo -e "\${YELLOW}[BLACKLIST]\${NC} Forcefully excluded: \${BLACKLIST_PKGS[*]}"
    fi
fi

if [[ \${#MISSING_TARGETS[@]} -gt 0 ]]; then
    echo -e "\${YELLOW}[ADD]\${NC} \${#MISSING_TARGETS[@]} declared target(s) need installation:"
    printf '  + %s\n' "\${MISSING_TARGETS[@]}"
fi
if [[ \${#REMOVED_TARGETS[@]} -gt 0 ]]; then
    echo -e "\${YELLOW}[REMOVE]\${NC} \${#REMOVED_TARGETS[@]} declared target(s) removed from manifest:"
    printf '  - %s\n' "\${REMOVED_TARGETS[@]}"
fi

if [[ "\$ACTION" == "sync" ]]; then
    if [[ \${#REMOVED_PACKAGES[@]} -gt 0 ]]; then
        echo -e "\${CYAN}[SYNC]\${NC} Removing packages no longer declared..."
        pacman -Rnsdd --noconfirm "\${PACMAN_ASK_ARGS[@]}" "\${REMOVED_PACKAGES[@]}"
    fi

    if [[ \${#MISSING_PACKAGES[@]} -gt 0 ]]; then
        echo -e "\${CYAN}[SYNC]\${NC} Installing declared package/group members..."
        pacman -S --needed --noconfirm "\${PACMAN_ASK_ARGS[@]}" "\${MISSING_PACKAGES[@]}"
    fi

    : > "\$PACKAGE_STATE"
    for target in "\${!desired_target_kind[@]}"; do
        if [[ "\${desired_target_kind[\$target]}" == "group" ]]; then
            members="\${desired_group_members[\$target]}"
            compact_members="\$(tr '\n' ' ' <<< "\$members" | sed 's/[[:space:]]*\$//')"
            printf 'group|%s|%s\n' "\$target" "\$compact_members" >> "\$PACKAGE_STATE"
        else
            printf 'package|%s\n' "\$target" >> "\$PACKAGE_STATE"
        fi
    done
    sort -o "\$PACKAGE_STATE" "\$PACKAGE_STATE"

    CURRENT_KERNEL_SORTED="\$(printf '%s\n' "\${KERNEL_PKGS_LIST[@]}" | sort)"
    PREVIOUS_KERNEL_SORTED=""
    [[ -f "\$KERNEL_STATE" ]] && PREVIOUS_KERNEL_SORTED="\$(sort "\$KERNEL_STATE")"
    if [[ "\$CURRENT_KERNEL_SORTED" != "\$PREVIOUS_KERNEL_SORTED" ]]; then
        if command -v grub-mkconfig &>/dev/null && [[ -d /boot/grub ]]; then
            echo -e "\${CYAN}[GRUB]\${NC} [system] changed, remaking grub.cfg"
            grub-mkconfig -o /boot/grub/grub.cfg
        fi
    fi
    printf '%s\n' "\${KERNEL_PKGS_LIST[@]}" | sort > "\$KERNEL_STATE"
fi

declare -A desired_user=()
declare -A desired_groups=()
declare -A desired_shell=()
for user in "\${!USERS[@]}"; do
    desired_user["\$user"]=1
    desired_groups["\$user"]="\${USER_GROUPS[\$user]-}"
    desired_shell["\$user"]="\${USER_SHELLS[\$user]-/usr/bin/bash}"
done

mapfile -t PREVIOUS_USERS < <(cat "\$USER_STATE" 2>/dev/null | sort -u || true)
USER_ADDED=()
USER_REMOVED=()
USER_CHANGED=()

user_is_converged() {
    local user="\$1"
    local wanted_shell="\${desired_shell[\$user]}"
    local current_shell
    current_shell="\$(getent passwd "\$user" | cut -d: -f7)"
    [[ "\$current_shell" == "\$wanted_shell" ]] || return 1

    local wanted_groups actual_groups
    wanted_groups="\$(parse_list "\${desired_groups[\$user]}")"
    actual_groups="\$(id -nG "\$user" | tr ' ' '\n' | grep -vx "\$(id -gn "\$user")" | sort || true)"
    wanted_groups="\$(printf '%s\n' "\$wanted_groups" | sed '/^[[:space:]]*\$/d' | sort)"
    [[ "\$actual_groups" == "\$wanted_groups" ]]
}

for user in "\${!desired_user[@]}"; do
    if ! id "\$user" &>/dev/null; then
        USER_ADDED+=("\$user")
    elif ! user_is_converged "\$user"; then
        USER_CHANGED+=("\$user")
    fi
done
for user in "\${PREVIOUS_USERS[@]}"; do
    [[ -n "\$user" ]] || continue
    if [[ -z "\${desired_user[\$user]+x}" ]] && id "\$user" &>/dev/null; then
        USER_REMOVED+=("\$user")
    fi
done

for user in "\${!USER_SERVICES[@]}"; do
    if [[ -z "\${desired_user[\$user]+x}" ]]; then
        echo -e "\${RED}[FAIL]\${NC} User-services section references undeclared user '\$user'."
        exit 1
    fi
done

service_is_enabled() {
    local service="\$1"
    case "\$INIT" in
        openrc)
            rc-update show default 2>/dev/null | grep -Eq "(^|[[:space:]])\${service}([[:space:]]|\$)"
            ;;
        dinit)
            [[ -L "/etc/dinit.d/boot.d/\$service" ]]
            ;;
    esac
}

if [[ "\$ACTION" == "check" ]]; then
    DRIFT=0

    if [[ \${#MISSING_TARGETS[@]} -gt 0 || \${#REMOVED_TARGETS[@]} -gt 0 || \${#MISSING_PACKAGES[@]} -gt 0 || \${#REMOVED_PACKAGES[@]} -gt 0 ]]; then
        echo -e "\${YELLOW}[CHECK]\${NC} Packages differ from the manifest."
        DRIFT=1
    fi

    for user in "\${USER_ADDED[@]}"; do
        echo -e "\${YELLOW}[CHECK]\${NC} User '\$user' would be created."
        DRIFT=1
    done
    for user in "\${USER_REMOVED[@]}"; do
        echo -e "\${YELLOW}[CHECK]\${NC} User '\$user' would be removed."
        DRIFT=1
    done
    for user in "\${USER_CHANGED[@]}"; do
        echo -e "\${YELLOW}[CHECK]\${NC} User '\$user' has a different shell or groups."
        DRIFT=1
    done

    for service in "\${ENABLED_SERVICES[@]}"; do
        if ! service_is_enabled "\$service"; then
            echo -e "\${YELLOW}[CHECK]\${NC} Service '\$service' is not enabled."
            DRIFT=1
        fi
    done
    while IFS= read -r service; do
        [[ -n "\$service" ]] || continue
        if [[ " \${ENABLED_SERVICES[*]} " != *" \$service "* ]] && service_is_enabled "\$service"; then
            echo -e "\${YELLOW}[CHECK]\${NC} Service '\$service' would be disabled."
            DRIFT=1
        fi
    done < <(cat "\$SERVICE_STATE" 2>/dev/null || true)

    declare -A check_user_services=()
    for user in "\${!USER_SERVICES[@]}"; do
        while IFS= read -r service; do
            [[ -n "\$service" ]] || continue
            check_user_services["\$user|\$service"]=1
            if ! grep -qxF "\$user|\$service" "\$USER_SERVICE_STATE" 2>/dev/null; then
                echo -e "\${YELLOW}[CHECK]\${NC} User service '\$service' for '\$user' would be enabled."
                DRIFT=1
            fi
        done < <(parse_list "\${USER_SERVICES[\$user]}")
    done
    while IFS= read -r entry; do
        [[ -n "\$entry" ]] || continue
        if [[ -z "\${check_user_services[\$entry]+x}" ]]; then
            echo -e "\${YELLOW}[CHECK]\${NC} User service '\${entry#*|}' for '\${entry%%|*}' would be disabled."
            DRIFT=1
        fi
    done < <(cat "\$USER_SERVICE_STATE" 2>/dev/null || true)

    expected_sudoers=""
    if [[ "\$WHEEL_SUDO_MODE" == *no_sudo_password* ]]; then
        expected_sudoers='%wheel ALL=(ALL:ALL) NOPASSWD: ALL'
    elif [[ "\$WHEEL_SUDO_MODE" == allowed* ]]; then
        expected_sudoers='%wheel ALL=(ALL:ALL) ALL'
    fi
    if [[ -n "\$expected_sudoers" ]]; then
        if [[ ! -f /etc/sudoers.d/wheel ]] || ! printf '%s\n' "\$expected_sudoers" | cmp -s - /etc/sudoers.d/wheel || [[ "\$(stat -c '%a' /etc/sudoers.d/wheel)" != "440" ]]; then
            echo -e "\${YELLOW}[CHECK]\${NC} /etc/sudoers.d/wheel differs from the manifest."
            DRIFT=1
        fi
    elif [[ -z "\$WHEEL_SUDO_MODE" && -f /etc/sudoers.d/wheel ]]; then
        echo -e "\${YELLOW}[CHECK]\${NC} /etc/sudoers.d/wheel would be removed."
        DRIFT=1
    fi

    if [[ -n "\$DECLARED_HOSTNAME" && "\$(cat /etc/hostname 2>/dev/null || true)" != "\$DECLARED_HOSTNAME" ]]; then
        echo -e "\${YELLOW}[CHECK]\${NC} Hostname would be set to '\$DECLARED_HOSTNAME'\$HOSTNAME_NOTE."
        DRIFT=1
    fi

    if [[ -n "\$DECLARED_TIMEZONE" && -e "/usr/share/zoneinfo/\$DECLARED_TIMEZONE" ]]; then
        if [[ "\$(readlink -f /etc/localtime 2>/dev/null || true)" != "\$(readlink -f "/usr/share/zoneinfo/\$DECLARED_TIMEZONE")" ]]; then
            echo -e "\${YELLOW}[CHECK]\${NC} Timezone would be set to '\$DECLARED_TIMEZONE'\$TIMEZONE_NOTE."
            DRIFT=1
        fi
    fi

    if [[ -n "\$DECLARED_LOCALE" ]]; then
        if ! awk -v l="\$DECLARED_LOCALE \${DECLARED_LOCALE##*.}" '{ sub(/[[:space:]]+\$/, "") } \$0 == l { f = 1 } END { exit !f }' /etc/locale.gen 2>/dev/null || [[ "\$(cat /etc/locale.conf 2>/dev/null || true)" != "LANG=\$DECLARED_LOCALE" ]]; then
            echo -e "\${YELLOW}[CHECK]\${NC} Locale would be set to '\$DECLARED_LOCALE'\$LOCALE_NOTE."
            DRIFT=1
        fi
    fi

    if [[ "\$CMDLINE_DECLARED" == 1 && -f /etc/default/grub ]]; then
        if [[ "\$(sed -n 's/^GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"\$/\1/p' /etc/default/grub)" != "\$DECLARED_CMDLINE" ]]; then
            echo -e "\${YELLOW}[CHECK]\${NC} Kernel cmdline would be set to '\$DECLARED_CMDLINE'\$CMDLINE_NOTE."
            DRIFT=1
        fi
    fi

    if [[ "\$DRIFT" -eq 1 ]]; then
        echo -e "\${YELLOW}[CHECK]\${NC} Declarative state differs from the manifest."
        exit 1
    fi
    echo -e "\${GREEN}[OK]\${NC} System matches the manifest."
    exit 0
fi

for user in "\${USER_ADDED[@]}"; do
    shell="\${desired_shell[\$user]}"
    groups="\${desired_groups[\$user]}"
    [[ -x "\$shell" ]] || { echo -e "\${RED}[FAIL]\${NC} Shell '\$shell' for '\$user' does not exist."; exit 1; }
    args=(-m -s "\$shell")
    if [[ -n "\$groups" ]]; then
        mapfile -t gs < <(parse_list "\$groups")
        args+=( -G "\$(IFS=,; echo "\${gs[*]}")" )
    fi
    echo -e "\${CYAN}[USER]\${NC} Creating \$user"
    useradd "\${args[@]}" "\$user"
    home="\$(getent passwd "\$user" | cut -d: -f6)"
    [[ -n "\$home" && -d "\$home" ]] && chown -R "\$user:\$user" "\$home"
done

for user in "\${USER_CHANGED[@]}"; do
    shell="\${desired_shell[\$user]}"
    groups="\${desired_groups[\$user]}"
    [[ -x "\$shell" ]] || { echo -e "\${RED}[FAIL]\${NC} Shell '\$shell' for '\$user' does not exist."; exit 1; }
    usermod -s "\$shell" "\$user"
    if [[ -n "\$groups" ]]; then
        mapfile -t gs < <(parse_list "\$groups")
        usermod -G "\$(IFS=,; echo "\${gs[*]}")" "\$user"
    else
        usermod -G '' "\$user"
    fi
done

service_enable() {
    local service="\$1"
    case "\$INIT" in
        openrc)
            rc-update add "\$service" default
            ;;
        dinit)
            mkdir -p /etc/dinit.d/boot.d
            [[ -e "/etc/dinit.d/\$service" ]] || return 0
            ln -sfn "../\$service" "/etc/dinit.d/boot.d/\$service"
            ;;
    esac
}

service_disable() {
    local service="\$1"
    case "\$INIT" in
        openrc) rc-update del "\$service" default || true ;;
        dinit) rm -f "/etc/dinit.d/boot.d/\$service" ;;
    esac
}

declare -A wanted_services=()
for service in "\${ENABLED_SERVICES[@]}"; do wanted_services["\$service"]=1; done

mapfile -t OLD_SERVICES < <(cat "\$SERVICE_STATE" 2>/dev/null | sort -u || true)
declare -A old_services=()
for service in "\${OLD_SERVICES[@]}"; do [[ -n "\$service" ]] && old_services["\$service"]=1; done

for service in "\${!wanted_services[@]}"; do
    if [[ -z "\${old_services[\$service]+x}" ]] || ! service_is_enabled "\$service"; then
        echo -e "\${CYAN}[ENABLE]\${NC} \$service"
        service_enable "\$service"
    fi
done
for service in "\${!old_services[@]}"; do
    if [[ -z "\${wanted_services[\$service]+x}" ]]; then
        echo -e "\${CYAN}[DISABLE]\${NC} \$service"
        service_disable "\$service"
    fi
done

user_service_enable() {
    local user="\$1" service="\$2"
    local home uid
    home="\$(getent passwd "\$user" | cut -d: -f6)"
    uid="\$(id -u "\$user")"

    case "\$INIT" in
        openrc)
            mkdir -p "\$home/.config/rc/runlevels/default"
            if [[ -e "/etc/user/init.d/\$service" ]]; then
                ln -sfn "/etc/user/init.d/\$service" "\$home/.config/rc/runlevels/default/\$service"
            else
                echo -e "\${YELLOW}[WARN]\${NC} OpenRC user service '\$service' not found for \$user."
            fi
            chown -R "\$user:\$user" "\$home/.config"
            ;;
        dinit)
            local user_dinit_dir="\$home/.config/dinit.d"
            mkdir -p "\$user_dinit_dir/boot.d"

            local src=""
            if [[ -e "/etc/dinit.d/user/\$service" ]]; then
                src="/etc/dinit.d/user/\$service"
            elif [[ -e "/usr/lib/dinit.d/user/\$service" ]]; then
                src="/usr/lib/dinit.d/user/\$service"
            elif [[ -e "\$user_dinit_dir/\$service" ]]; then
                src="\$user_dinit_dir/\$service"
            else
                echo -e "\${YELLOW}[WARN]\${NC} dinit user service '\$service' not found for \$user."
                return 1
            fi

            ln -sfn "\$src" "\$user_dinit_dir/boot.d/\$service"
            chown -R "\$user:\$user" "\$home/.config"
            ;;
    esac
}

user_service_disable() {
    local user="\$1" service="\$2"
    local home
    home="\$(getent passwd "\$user" 2>/dev/null | cut -d: -f6 || true)"
    [[ -n "\$home" ]] || return 0

    case "\$INIT" in
        openrc) rm -f "\$home/.config/rc/runlevels/default/\$service" ;;
        dinit) rm -f "\$home/.config/dinit.d/boot.d/\$service" ;;
    esac
}

mapfile -t OLD_USER_SERVICES < <(cat "\$USER_SERVICE_STATE" 2>/dev/null || true)
declare -A wanted_user_services=()
declare -A old_user_services=()

for user in "\${!USER_SERVICES[@]}"; do
    while IFS= read -r service; do
        [[ -n "\$service" ]] || continue
        wanted_user_services["\$user|\$service"]=1
    done < <(parse_list "\${USER_SERVICES[\$user]}")
done
for entry in "\${OLD_USER_SERVICES[@]}"; do
    [[ -n "\$entry" ]] && old_user_services["\$entry"]=1
done

declare -A reconciled_user_services=()
for entry in "\${!wanted_user_services[@]}"; do
    user="\${entry%%|*}"
    service="\${entry#*|}"

    if [[ -n "\${old_user_services[\$entry]+x}" ]]; then
        reconciled_user_services["\$entry"]=1
        continue
    fi

    echo -e "\${CYAN}[USER ENABLE]\${NC} \$service for \$user"
    if user_service_enable "\$user" "\$service"; then
        reconciled_user_services["\$entry"]=1
    fi
done
for entry in "\${!old_user_services[@]}"; do
    if [[ -z "\${wanted_user_services[\$entry]+x}" ]]; then
        user="\${entry%%|*}"
        service="\${entry#*|}"
        if id "\$user" &>/dev/null; then
            echo -e "\${CYAN}[USER DISABLE]\${NC} \$service for \$user"
            user_service_disable "\$user" "\$service"
        fi
    fi
done

for user in "\${USER_REMOVED[@]}"; do
    echo -e "\${CYAN}[USER]\${NC} Removing account \$user (home directory is preserved)"
    userdel "\$user"
done

if [[ "\$ACTION" == "sync" ]]; then
    mkdir -p /etc/sudoers.d
    if [[ -n "\$WHEEL_SUDO_MODE" ]]; then
        expected_sudoers=""
        if [[ "\$WHEEL_SUDO_MODE" == *no_sudo_password* ]]; then
            expected_sudoers='%wheel ALL=(ALL:ALL) NOPASSWD: ALL'
        elif [[ "\$WHEEL_SUDO_MODE" == allowed* ]]; then
            expected_sudoers='%wheel ALL=(ALL:ALL) ALL'
        else
            echo -e "\${YELLOW}[WARN]\${NC} Unknown sudo wheel mode '\$WHEEL_SUDO_MODE' in manifest, skipping."
        fi
        if [[ -n "\$expected_sudoers" ]]; then
            sudoers_changed=0
            if [[ ! -f /etc/sudoers.d/wheel ]]; then
                sudoers_changed=1
            elif ! printf '%s\n' "\$expected_sudoers" | cmp -s - /etc/sudoers.d/wheel; then
                sudoers_changed=1
            elif [[ "\$(stat -c '%a' /etc/sudoers.d/wheel)" != "440" ]]; then
                sudoers_changed=1
            fi
            if [[ "\$sudoers_changed" -eq 1 ]]; then
                if [[ "\$WHEEL_SUDO_MODE" == *no_sudo_password* ]]; then
                    echo -e "\${CYAN}[SUDO]\${NC} Granting wheel passwordless sudo"
                else
                    echo -e "\${CYAN}[SUDO]\${NC} Granting wheel sudo"
                fi
                printf '%s\n' "\$expected_sudoers" > /etc/sudoers.d/wheel
                chmod 440 /etc/sudoers.d/wheel
            fi
        fi
    elif [[ -f /etc/sudoers.d/wheel ]]; then
        echo -e "\${CYAN}[SUDO]\${NC} Removing wheel sudo access (not declared in manifest)"
        rm -f /etc/sudoers.d/wheel
    fi
fi

if [[ "\$ACTION" == "sync" && -n "\$DECLARED_HOSTNAME" ]]; then
    CURRENT_HOSTNAME="\$(cat /etc/hostname 2>/dev/null || true)"
    if [[ "\$CURRENT_HOSTNAME" != "\$DECLARED_HOSTNAME" ]]; then
        echo -e "\${CYAN}[HOSTNAME]\${NC} Setting hostname to \$DECLARED_HOSTNAME\$HOSTNAME_NOTE"
        echo "\$DECLARED_HOSTNAME" > /etc/hostname
        if [[ -f /etc/hosts ]] && grep -q '^127\.0\.1\.1' /etc/hosts; then
            sed -i "s/^127\.0\.1\.1.*/127.0.1.1   \${DECLARED_HOSTNAME}.localdomain \${DECLARED_HOSTNAME}/" /etc/hosts
        else
            echo "127.0.1.1   \${DECLARED_HOSTNAME}.localdomain \${DECLARED_HOSTNAME}" >> /etc/hosts
        fi
    fi
fi

if [[ "\$ACTION" == "sync" && -n "\$DECLARED_TIMEZONE" ]]; then
    ZONEINFO_PATH="/usr/share/zoneinfo/\$DECLARED_TIMEZONE"
    if [[ -e "\$ZONEINFO_PATH" ]]; then
        CURRENT_TIMEZONE="\$(readlink -f /etc/localtime 2>/dev/null || true)"
        EXPECTED_TIMEZONE="\$(readlink -f "\$ZONEINFO_PATH")"
        if [[ "\$CURRENT_TIMEZONE" != "\$EXPECTED_TIMEZONE" ]]; then
            echo -e "\${CYAN}[TIMEZONE]\${NC} Setting timezone to \$DECLARED_TIMEZONE\$TIMEZONE_NOTE"
            ln -sf "\$ZONEINFO_PATH" /etc/localtime
        fi
    else
        echo -e "\${YELLOW}[WARN]\${NC} '\$DECLARED_TIMEZONE' not found under /usr/share/zoneinfo, skipping."
    fi
fi

if [[ "\$ACTION" == "sync" && -n "\$DECLARED_LOCALE" ]]; then
    LOCALE_LINE="\$DECLARED_LOCALE \${DECLARED_LOCALE##*.}"
    if ! grep -qxF "\$LOCALE_LINE" /usr/share/i18n/SUPPORTED; then
        echo -e "\${YELLOW}[WARN]\${NC} Locale '\$DECLARED_LOCALE' is not supported, skipping."
    else
        if ! awk -v l="\$LOCALE_LINE" '{ sub(/[[:space:]]+\$/, "") } \$0 == l { f = 1 } END { exit !f }' /etc/locale.gen; then
            echo -e "\${CYAN}[LOCALE]\${NC} Generating \$DECLARED_LOCALE"
            echo "\$LOCALE_LINE" >> /etc/locale.gen
            locale-gen
        fi
        if [[ "\$(cat /etc/locale.conf 2>/dev/null)" != "LANG=\$DECLARED_LOCALE" ]]; then
            echo -e "\${CYAN}[LOCALE]\${NC} Setting LANG to \$DECLARED_LOCALE\$LOCALE_NOTE"
            echo "LANG=\$DECLARED_LOCALE" > /etc/locale.conf
        fi
    fi
fi

if [[ "\$ACTION" == "sync" && "\$CMDLINE_DECLARED" == 1 && -f /etc/default/grub ]]; then
    CURRENT_CMDLINE="\$(sed -n 's/^GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"\$/\1/p' /etc/default/grub)"
    if [[ "\$CURRENT_CMDLINE" != "\$DECLARED_CMDLINE" ]]; then
        echo -e "\${CYAN}[GRUB]\${NC} Setting kernel cmdline to '\$DECLARED_CMDLINE'\$CMDLINE_NOTE"
        if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub; then
            CMD="\$DECLARED_CMDLINE" awk '/^GRUB_CMDLINE_LINUX_DEFAULT=/ { print "GRUB_CMDLINE_LINUX_DEFAULT=\"" ENVIRON["CMD"] "\""; next } { print }' /etc/default/grub > /etc/default/grub.new
            mv /etc/default/grub.new /etc/default/grub
        else
            echo "GRUB_CMDLINE_LINUX_DEFAULT=\"\$DECLARED_CMDLINE\"" >> /etc/default/grub
        fi
        if command -v grub-mkconfig &>/dev/null && [[ -d /boot/grub ]]; then
            grub-mkconfig -o /boot/grub/grub.cfg
        fi
    fi
fi

printf '%s\n' "\${!wanted_services[@]}" | sort > "\$SERVICE_STATE"
printf '%s\n' "\${!desired_user[@]}" | sort > "\$USER_STATE"
printf '%s\n' "\${!reconciled_user_services[@]}" | sort > "\$USER_SERVICE_STATE"
printf '%s\n' "\${BLACKLIST_PKGS[@]}" | sort > "\$BLACKLIST_STATE"

echo -e "\${GREEN}[OK]\${NC} APK reconciliation complete."
APK_EOF
chmod +x /usr/bin/apk

mkdir -p /etc/daras /var/lib/apk
info "Using the manifest at /etc/daras/daras.conf."

info "Synchronizing declarative package state..."
apk sync --always-yes
pacman -S geocode-glib librsvg --noconfirm --ask=4

if [ -f others/daras.svg ]; then
    mkdir -p /usr/share/icons/hicolor/scalable/apps/ && mkdir -p /usr/share/pixmaps/ 
    cp others/daras.svg /usr/share/icons/hicolor/scalable/apps/daras.svg
    cp others/daras.svg /usr/share/pixmaps/daras.svg
fi
rm -f /usr/share/pixmaps/artixlinux-logo.svg /usr/share/pixmaps/artixlinux-logo.png /usr/share/pixmaps/artixlinux-logo-text-dark.svg /usr/share/pixmaps/artixlinux-logo-text.svg
ln -sf /usr/share/pixmaps/daras.svg /usr/share/pixmaps/artixlinux-logo.svg && ln -sf /usr/share/pixmaps/daras.svg /usr/share/pixmaps/artixlinux-logo.png
chmod +x others/gdmpatch.sh && ./others/gdmpatch.sh

if [ -f /etc/default/grub ]; then
    sed -i 's/GRUB_DISTRIBUTOR="Arch"/GRUB_DISTRIBUTOR="Daras"/' /etc/default/grub
    sed -i 's/GRUB_DISTRIBUTOR="Artix"/GRUB_DISTRIBUTOR="Daras"/' /etc/default/grub
fi
sed -i 's/^NAME=.*/NAME="Daras"/' /etc/os-release
sed -i 's/^PRETTY_NAME=.*/PRETTY_NAME="Daras Linux"/' /etc/os-release
sed -i 's/^ID=.*/ID=daras/' /etc/os-release

if grep -q "^LOGO=" /etc/os-release; then
    sed -i 's/^LOGO=.*/LOGO=daras/' /etc/os-release
else
    echo 'LOGO=daras' >> /etc/os-release
fi

cat > /etc/lsb-release << 'LSB_EOF'
DISTRIB_ID="Daras"
DISTRIB_RELEASE="rolling"
DISTRIB_DESCRIPTION="Daras Linux"
LSB_EOF

info "Installing GRUB..."
if [ "\${BOOT_MODE}" = "uefi" ]; then
    pacman -S --noconfirm grub efibootmgr
    echo 'GRUB_DISABLE_BOOTNEXT=true' >> /etc/default/grub
    grub-install --target=x86_64-efi --efi-directory=/boot/efi
else
    pacman -S --noconfirm grub
    grub-install --recheck "\${GRUB_DISK}"
fi
grub-mkconfig -o /boot/grub/grub.cfg

ONE_CMD="\$(awk '
    /^\[1cmd\][[:space:]]*$/ {
        in_section = 1
        next
    }
    /^\[/ {
        if (in_section) exit
    }
    in_section && /^[[:space:]]*sh[[:space:]]*=/ {
        sub(/^[^=]*=[[:space:]]*/, "")
        if (substr(\$0, 1, 1) == "\"" && substr(\$0, length(\$0), 1) == "\"") {
            \$0 = substr(\$0, 2, length(\$0) - 2)
        }
        print
        exit
    }
' /etc/daras/daras.conf)"

if [[ -n "\$ONE_CMD" && ! -e /var/lib/daras/1cmd.done ]]; then
    mkdir -p /var/lib/daras
    info "Executing one-time command..."
    sh -c "\$ONE_CMD"
    touch /var/lib/daras/1cmd.done
fi

echo ""
info "============================================================"
info " Set the ROOT password:"
info "============================================================"
while ! passwd; do
    warn "Password change failed or passwords did not match. Please try again."
done

echo ""
info "============================================================"
info " Installation complete!"
info "============================================================"
info " Exit the chroot and reboot:"
info ""
info "   exit"
info "   umount -R /mnt"
info "   reboot"
info "============================================================"
CHROOT_EOF

chmod +x /mnt/root/chroot-install.sh
info "In-chroot script written."
mkdir -p /mnt/daras && cp -r * /mnt/daras
echo ""

info "============================================================"
info " ENTERING CHROOT"
info "============================================================"
echo ""
artix-chroot /mnt /bin/bash /root/chroot-install.sh

info "============================================================"
info " CLEANUP"
info "============================================================"
rm -rf /mnt/root/chroot-install.sh
rm -rf /mnt/daras
info "Unmounting filesystems..."
umount -R /mnt 2>/dev/null

echo ""
info "============================================================"
info " All done! Remove your installation media and reboot."
info "============================================================"
