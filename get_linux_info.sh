#!/usr/bin/env bash

# Usage: ./get_linux_info.sh <path-to-fpc-sources> <path-to-lazarus-sources> [lazarus-widgetset]
# Linux and macOS: run with Bash. Windows: run from Bash on Windows (for example Git Bash).

set -u

if [[ $# -lt 2 || $# -gt 3 ]]; then
    printf 'Usage: %s <FPC-source-path> <Lazarus-source-path> [lazarus-widgetset]\n' "$0" >&2
    exit 2
fi

normalize_path() {
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -u "$1"
    else
        printf '%s' "$1"
    fi
}

fpc_path=$(normalize_path "$1")
lazarus_path=$(normalize_path "$2")
lazarus_widgetset=${3:-'could not be determined'}
os_type=$(uname -s 2>/dev/null || printf 'unknown')

git_revision() {
    local path=$1
    local revision

    if ! command -v git >/dev/null 2>&1; then
        printf 'git is not installed'
    elif [[ ! -d "$path" ]]; then
        printf 'Directory not found: %s' "$path"
    elif revision=$(git -C "$path" rev-parse --verify HEAD 2>/dev/null); then
        printf '%s' "$revision"
    else
        printf 'Git commit not found: %s' "$path"
    fi
}

powershell_value() {
    local expression=$1
    local value=''
    local shell

    if command -v powershell.exe >/dev/null 2>&1; then
        shell=powershell.exe
    elif command -v powershell >/dev/null 2>&1; then
        shell=powershell
    else
        return 1
    fi

    value=$($shell -NoProfile -NonInteractive -Command \
        "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; $expression" \
        2>/dev/null | tr -d '\r') || return 1
    printf '%s' "${value%%$'\n'*}"
}

get_gsetting() {
    local schema=$1
    local key=$2
    local value

    command -v gsettings >/dev/null 2>&1 || return 1
    value=$(gsettings get "$schema" "$key" 2>/dev/null) || return 1
    value=${value#\'}
    value=${value%\'}
    value=${value#\"}
    value=${value%\"}
    [[ -n "$value" && "$value" != "nothing" ]] || return 1
    printf '%s' "$value"
}

linux_desktop_theme() {
    local desktop=${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-}}
    local theme=''
    local config_file

    case "$(printf '%s' "$desktop" | tr '[:upper:]' '[:lower:]')" in
        *kde*|*plasma*)
            if command -v kreadconfig6 >/dev/null 2>&1; then
                theme=$(kreadconfig6 --file plasmarc --group Theme --key name 2>/dev/null || true)
            elif command -v kreadconfig5 >/dev/null 2>&1; then
                theme=$(kreadconfig5 --file plasmarc --group Theme --key name 2>/dev/null || true)
            fi
            ;;
        *xfce*)
            if command -v xfconf-query >/dev/null 2>&1; then
                theme=$(xfconf-query -c xsettings -p /Net/ThemeName 2>/dev/null || true)
            fi
            ;;
        *cinnamon*) theme=$(get_gsetting org.cinnamon.desktop.interface gtk-theme 2>/dev/null || true) ;;
        *mate*) theme=$(get_gsetting org.mate.interface gtk-theme 2>/dev/null || true) ;;
        *gnome*|*ubuntu*) theme=$(get_gsetting org.gnome.desktop.interface gtk-theme 2>/dev/null || true) ;;
        *lxqt*)
            config_file=${XDG_CONFIG_HOME:-$HOME/.config}/lxqt/lxqt.conf
            if [[ -r "$config_file" ]]; then
                theme=$(awk -F= '/^\[General\]$/ { in_general=1; next } /^\[/ { in_general=0 } in_general && $1 ~ /^[[:space:]]*theme[[:space:]]*$/ { sub(/^[[:space:]]+/, "", $2); sub(/[[:space:]]+$/, "", $2); print $2; exit }' "$config_file")
            fi
            ;;
    esac

    if [[ -z "$theme" ]]; then
        theme=$(get_gsetting org.gnome.desktop.interface gtk-theme 2>/dev/null || true)
    fi

    if [[ -n "$theme" ]]; then
        printf '%s' "$theme"
    else
        printf 'could not be determined'
    fi
}

linux_graphics_session() {
    local session_type=${XDG_SESSION_TYPE:-}

    if [[ -z "$session_type" ]]; then
        if [[ -n ${WAYLAND_DISPLAY:-} ]]; then
            session_type=wayland
        elif [[ -n ${DISPLAY:-} ]]; then
            session_type=x11
        else
            session_type='not detected'
        fi
    fi

    case "$(printf '%s' "$session_type" | tr '[:upper:]' '[:lower:]')" in
        wayland) printf 'Wayland' ;;
        x11|xorg) printf 'X11' ;;
        *) printf '%s' "$session_type" ;;
    esac
}

linux_window_manager() {
    local manager=''
    local process_name display_name

    if command -v wmctrl >/dev/null 2>&1; then
        manager=$(wmctrl -m 2>/dev/null | sed -n 's/^Name:[[:space:]]*//p' | head -n 1)
    fi

    if [[ -n "$manager" ]]; then
        printf '%s' "$manager"
        return
    fi

    if command -v pgrep >/dev/null 2>&1; then
        while IFS=: read -r process_name display_name; do
            if pgrep -x "$process_name" >/dev/null 2>&1; then
                printf '%s' "$display_name"
                return
            fi
        done <<'EOF'
gnome-shell:GNOME Shell (Mutter)
kwin_wayland:KWin (Wayland)
kwin_x11:KWin (X11)
xfwm4:xfwm4 (Xfce)
muffin:Muffin (Cinnamon)
marco:Marco (MATE)
sway:Sway
Hyprland:Hyprland
wayfire:Wayfire
labwc:labwc
openbox:Openbox
i3:i3
bspwm:bspwm
EOF
    fi

    printf 'could not be determined'
}

os_name='could not be determined'
os_bits='could not be determined'
desktop='could not be determined'
session='could not be determined'
manager='could not be determined'
theme='could not be determined'

case "$os_type" in
    Linux*)
        if [[ -r /etc/os-release ]]; then
            # shellcheck disable=SC1091
            . /etc/os-release
            os_name=${PRETTY_NAME:-${NAME:-$os_name}}
        fi

        bits=$(getconf LONG_BIT 2>/dev/null || true)
        if [[ -n "$bits" ]]; then
            os_bits="${bits}-bit"
        fi
        desktop=${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-'could not be determined'}}
        session=$(linux_graphics_session)
        manager=$(linux_window_manager)
        theme=$(linux_desktop_theme)
        ;;
    Darwin*)
        product=$(sw_vers -productName 2>/dev/null || true)
        version=$(sw_vers -productVersion 2>/dev/null || true)
        if [[ -n "$product" && -n "$version" ]]; then
            os_name="$product $version"
        elif [[ -n "$product" ]]; then
            os_name=$product
        else
            os_name='macOS'
        fi

        bits=$(getconf LONG_BIT 2>/dev/null || true)
        case "$(uname -m 2>/dev/null || true)" in
            arm64|aarch64|x86_64) bits=64 ;;
            i386|i486|i586|i686) bits=32 ;;
        esac
        if [[ -n "$bits" ]]; then
            os_bits="${bits}-bit"
        fi
        desktop='Aqua'
        session='Aqua'
        manager='WindowServer'
        if defaults read -g AppleInterfaceStyle 2>/dev/null | grep -qi dark; then
            theme='Dark'
        else
            theme='Light'
        fi
        ;;
    MINGW*|MSYS*|CYGWIN*|Windows_NT*)
        os_name=$(powershell_value '(Get-CimInstance -ClassName Win32_OperatingSystem).Caption' || true)
        if [[ -z "$os_name" ]]; then
            os_name='Microsoft Windows'
        fi

        architecture=${PROCESSOR_ARCHITEW6432:-${PROCESSOR_ARCHITECTURE:-}}
        case "${architecture^^}" in
            *64*|ARM64) os_bits='64-bit' ;;
            *86*|X86) os_bits='32-bit' ;;
            *)
                bits=$(powershell_value '[System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()' || true)
                case "${bits^^}" in
                    X64|ARM64) os_bits='64-bit' ;;
                    X86) os_bits='32-bit' ;;
                esac
                ;;
        esac
        desktop='Windows'
        session='Desktop'
        manager='Desktop Window Manager (DWM)'
        light_theme=$(powershell_value "(Get-ItemProperty -Path 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme" || true)
        case "$light_theme" in
            0) theme='Dark' ;;
            1) theme='Light' ;;
        esac
        ;;
    *)
        os_name=$(uname -s 2>/dev/null || printf 'could not be determined')
        bits=$(getconf LONG_BIT 2>/dev/null || true)
        if [[ -n "$bits" ]]; then
            os_bits="${bits}-bit"
        fi
        ;;
esac

printf 'FPC commit: %s\n' "$(git_revision "$fpc_path")"
printf 'Lazarus commit: %s\n' "$(git_revision "$lazarus_path")"
printf 'Lazarus widgetset: %s\n' "$lazarus_widgetset"
printf 'OS: %s\n' "$os_name"
printf 'OS bitness: %s\n' "$os_bits"
printf 'Graphics session: %s\n' "$session"
printf 'Window manager/compositor: %s\n' "$manager"
printf 'Desktop environment: %s\n' "$desktop"
printf 'Theme: %s\n' "$theme"
