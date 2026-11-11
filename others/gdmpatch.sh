#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=0
FORCE_HELPERS=0

C_CYAN=$'\033[0;36m'; C_GREEN=$'\033[0;32m'; C_YELLOW=$'\033[1;33m'
C_RED=$'\033[0;31m';  C_NC=$'\033[0m'

log()  { printf '%s[gdm-fix]%s %s\n' "$C_CYAN" "$C_NC" "$*"; }
ok()   { printf '%s[gdm-fix]%s %s\n' "$C_GREEN" "$C_NC" "$*"; }
warn() { printf '%s[gdm-fix]%s %s\n' "$C_YELLOW" "$C_NC" "$*"; }
die()  { printf '%s[gdm-fix]%s %s\n' "$C_RED" "$C_NC" "$*" >&2; exit 1; }

usage() {
    printf 'Usage: %s [--dry-run] [--force-helpers]\n\n' "${0##*/}"
    printf '  --dry-run        show what would change, touch nothing\n'
    printf '  --force-helpers  re-extract the gnome-session helpers even if present\n'
}

run() {
    if ((DRY_RUN)); then
        printf '  [dry-run] %s\n' "$*"
    else
        "$@"
    fi
}

write_file() {
    local path="$1"
    if ((DRY_RUN)); then
        log "  [dry-run] would write $path"
        cat >/dev/null
    else
        cat >"$path"
    fi
}

ORIG_ARGS=("$@")
while (($#)); do
    case "$1" in
        --dry-run)        DRY_RUN=1 ;;
        --force-helpers)  FORCE_HELPERS=1 ;;
        -h|--help)        usage; exit 0 ;;
        *)                die "Unknown option: $1" ;;
    esac
    shift
done

if [[ ${EUID} -ne 0 ]]; then
    command -v sudo >/dev/null 2>&1 || die "Run this script as root."
    exec sudo -- bash "$0" "${ORIG_ARGS[@]}"
fi

[[ -d /run/systemd/system ]] && die "This script is for non-systemd (elogind) systems only."
command -v pacman >/dev/null || die "pacman not found."
command -v bsdtar >/dev/null || die "bsdtar (libarchive) is required to extract the helpers."

SYSUSERS_BIN=$(command -v systemd-sysusers || command -v esysusers || true)
TMPFILES_BIN=$(command -v systemd-tmpfiles || command -v etmpfiles || true)
GNOME_HELPERS=(gnome-session-init-worker gnome-session-start gnome-session-stop gnome-session-ctl)
HELPER_PKG=gnome-session-sysvinit

LOGIN_SCHEMA=org.gnome.login-screen
LOGO_PNG=/usr/share/pixmaps/daras-gdm-logo.png
LOGO_SIZE=116
LOGO_OVERRIDE=/usr/share/glib-2.0/schemas/99_daras-gdm.gschema.override
SCHEMA_DIR=/usr/share/glib-2.0/schemas

GDM_INSTALLED=0
pacman -Q gdm &>/dev/null && GDM_INSTALLED=1

log "Applying GDM/gnome-session compatibility patches (display manager untouched)"
if ((GDM_INSTALLED)); then
    ok "gdm is installed"
else
    warn "gdm is not installed yet; the patches are still applied for later"
fi

install_greeter_accounts() {
    log "Preallocating GDM greeter accounts via sysusers"

    if ! getent group gdm >/dev/null; then
        warn "group 'gdm' does not exist yet; creating it"
        if ((DRY_RUN)); then
            printf '  [dry-run] groupadd --system --gid 120 gdm\n'
        elif ! groupadd --system --gid 120 gdm 2>/dev/null; then
            groupadd --system gdm
        fi
    fi

    mkdir -p /etc/sysusers.d/
    write_file /etc/sysusers.d/gdm-greeter.conf <<'EOF'
u! gdm-greeter - "GDM Greeter" /run/gdm/home/gdm-greeter /usr/sbin/nologin
m gdm-greeter gdm
u! gnome-initial-setup - "GNOME Initial Setup" /run/gdm/home/gnome-initial-setup /usr/sbin/nologin
m gnome-initial-setup gnome-initial-setup
EOF

    if [[ -n $SYSUSERS_BIN ]]; then
        run "$SYSUSERS_BIN"
    else
        warn "sysusers tool not found; using useradd/groupadd"
        getent passwd gdm-greeter >/dev/null || run useradd --system --user-group \
            --home-dir /run/gdm/home/gdm-greeter --shell /usr/sbin/nologin \
            --comment "GDM Greeter" gdm-greeter
        getent passwd gnome-initial-setup >/dev/null || run useradd --system --user-group \
            --home-dir /run/gdm/home/gnome-initial-setup --shell /usr/sbin/nologin \
            --comment "GNOME Initial Setup" gnome-initial-setup
    fi

    if ((!DRY_RUN)); then
        getent group gdm >/dev/null || die "Group 'gdm' is missing."
        usermod -aG gdm gdm-greeter
    fi
}

install_greeter_homes() {
    log "Registering GDM runtime/home directories with tmpfiles.d"
    write_file /etc/tmpfiles.d/gdm-greeter.conf <<'EOF'
d /run/gdm                          0711 root              gdm                 -
d /run/gdm/home/gdm-greeter          0700 gdm-greeter         gdm-greeter         -
d /run/gdm/home/gnome-initial-setup  0700 gnome-initial-setup gnome-initial-setup -
EOF

    if ((!DRY_RUN)); then
        install -d -m 0711 -o root -g gdm /run/gdm
        install -d -m 0700 -o gdm-greeter -g gdm-greeter /run/gdm/home/gdm-greeter
        install -d -m 0700 -o gnome-initial-setup -g gnome-initial-setup \
            /run/gdm/home/gnome-initial-setup
    fi
    [[ -n $TMPFILES_BIN ]] && run "$TMPFILES_BIN" --create /etc/tmpfiles.d/gdm-greeter.conf
    return 0
}

find_helper_package() {
    local ver cached
    ver=$(pacman -Si "$HELPER_PKG" 2>/dev/null | awk -F': +' '/^Version/{print $2; exit}')
    if [[ -n $ver ]]; then
        cached=$(ls -1 "/var/cache/pacman/pkg/${HELPER_PKG}-${ver}-"*.pkg.tar.zst 2>/dev/null | head -n1 || true)
    fi
    if [[ -z ${cached:-} ]]; then
        run pacman -Sw --noconfirm "$HELPER_PKG" >/dev/null
        cached=$(ls -1t /var/cache/pacman/pkg/${HELPER_PKG}-*.pkg.tar.zst 2>/dev/null | head -n1 || true)
    fi
    printf '%s\n' "${cached:-}"
}

install_gnome_session_helpers() {
    local f pkg tmp need=()
    for f in "${GNOME_HELPERS[@]}"; do
        [[ -x /usr/lib/$f ]] || need+=("$f")
    done
    ((FORCE_HELPERS)) && need=("${GNOME_HELPERS[@]}")

    if ((${#need[@]} == 0)); then
        ok "gnome-session helpers already present"
        return
    fi

    log "Installing gnome-session helpers from $HELPER_PKG (extracted, package not installed)"
    pkg=$(find_helper_package)
    if [[ -z $pkg ]]; then
        if ((DRY_RUN)); then
            warn "[dry-run] would download and extract $HELPER_PKG"
            return
        fi
        die "Could not locate a cached $HELPER_PKG package (check your repos/network)."
    fi

    for f in "${need[@]}"; do
        if ((DRY_RUN)); then
            printf '  [dry-run] extract /usr/lib/%s from %s\n' "$f" "$(basename "$pkg")"
            continue
        fi
        tmp=$(mktemp)
        if ! bsdtar -xOf "$pkg" "usr/lib/$f" >"$tmp"; then
            rm -f "$tmp"
            die "Failed to extract /usr/lib/$f from $pkg"
        fi
        install -m 0755 "$tmp" "/usr/lib/$f"
        rm -f "$tmp"
    done
    ((DRY_RUN)) || ok "gnome-session helpers installed"
}

find_logo_source() {
    local f
    for f in /usr/share/pixmaps/daras.svg /usr/share/icons/hicolor/scalable/apps/daras.svg; do
        [[ -r $f ]] && { printf '%s\n' "$f"; return 0; }
    done
    return 1
}

render_logo() {
    local src="$1"
    if command -v rsvg-convert >/dev/null; then
        rsvg-convert -w "$LOGO_SIZE" -h "$LOGO_SIZE" -o "$LOGO_PNG" "$src"
        return 0
    fi
    if command -v gjs >/dev/null; then
        gjs -c "const {GdkPixbuf} = imports.gi;
                GdkPixbuf.Pixbuf.new_from_file('$src')
                    .scale_simple($LOGO_SIZE, $LOGO_SIZE, GdkPixbuf.InterpType.BILINEAR)
                    .savev('$LOGO_PNG', 'png', [], []);"
        return 0
    fi
    if command -v python3 >/dev/null && python3 -c 'import gi' 2>/dev/null; then
        python3 - "$src" "$LOGO_PNG" "$LOGO_SIZE" <<'PY'
import sys
import gi
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import GdkPixbuf
src, dst, size = sys.argv[1], sys.argv[2], int(sys.argv[3])
pb = GdkPixbuf.Pixbuf.new_from_file(src)
pb.scale_simple(size, size, GdkPixbuf.InterpType.BILINEAR).savev(dst, 'png', [], [])
PY
        return 0
    fi
    return 1
}

install_gdm_logo() {
    local src
    log "Installing the Daras login-screen logo"

    if ! src=$(find_logo_source); then
        warn "no Daras logo found under /usr/share/pixmaps or /usr/share/icons; skipping"
        return 0
    fi

    if ((DRY_RUN)); then
        printf '  [dry-run] render %sx%s %s from %s\n' "$LOGO_SIZE" "$LOGO_SIZE" "$LOGO_PNG" "$src"
    elif ! render_logo "$src"; then
        warn "no SVG renderer available (rsvg-convert, gjs or python-gi); skipping"
        return 0
    fi

    write_file "$LOGO_OVERRIDE" <<EOF
[$LOGIN_SCHEMA]
logo='$LOGO_PNG'
EOF

    if ((!DRY_RUN)); then
        glib-compile-schemas "$SCHEMA_DIR"
        ok "login-screen logo set to $LOGO_PNG"
    fi
}

install_greeter_accounts
install_greeter_homes
install_gnome_session_helpers
install_gdm_logo

if ((DRY_RUN)); then
    warn "Dry run finished; nothing was changed."
    exit 0
fi

getent passwd gdm-greeter &>/dev/null || die "gdm-greeter account was not created."
id -nG gdm-greeter | tr ' ' '\n' | grep -qx gdm || die "gdm-greeter is not in group gdm."
for f in "${GNOME_HELPERS[@]}"; do
    [[ -x /usr/lib/$f ]] || die "/usr/lib/$f is missing."
done

if ((GDM_INSTALLED)); then
    if [[ -f /usr/lib/pam.d/gdm-launch-environment || -f /etc/pam.d/gdm-launch-environment ]]; then
        ok "GDM PAM configuration found"
    else
        warn "GDM is installed but its PAM configuration is missing"
    fi
    if [[ -f $LOGO_PNG ]] && gsettings list-schemas 2>/dev/null | grep -qx "$LOGIN_SCHEMA"; then
        logo=$(GSETTINGS_BACKEND=memory gsettings get "$LOGIN_SCHEMA" logo)
        [[ $logo == *daras-gdm-logo.png* ]] || die "Login-screen logo did not take effect ($logo)."
        ok "Login-screen logo verified"
    fi
fi
