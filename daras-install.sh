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

    SERVICE_PKGS="dbus elogind networkmanager cronie turnstile"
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

cat > /etc/os-release << 'OSR_EOF'
NAME="Daras"
PRETTY_NAME="Daras Linux"
ID=daras
BUILD_ID=rolling
ANSI_COLOR="38;2;23;147;209"
HOME_URL="https://github.com/beamyyl/Daras"
DOCUMENTATION_URL="https://github.com/beamyyl/Daras/blob/main/Documentation.md"
BUG_REPORT_URL="https://github.com/beamyyl/Daras/issues"
LOGO=daras
OSR_EOF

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
info "Installing apk..."
install -Dm755 "$SCRIPT_DIR/others/apk" /mnt/usr/bin/apk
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
