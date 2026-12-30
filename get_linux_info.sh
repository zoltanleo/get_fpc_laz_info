#!/usr/bin/env bash

# Usage: ./get_linux_info.sh <path-to-fpc-sources> <path-to-lazarus-sources>
# chmod +x get_linux_info.sh
# ./get_linux_info.sh /путь/к/fpc /путь/к/lazarus


set -u

if [[ $# -ne 2 ]]; then
    printf 'Использование: %s <путь-к-исходникам-FPC> <путь-к-исходникам-Lazarus>\n' "$0" >&2
    exit 2
fi

fpc_path=$1
lazarus_path=$2

git_revision() {
    local path=$1
    local revision

    if ! command -v git >/dev/null 2>&1; then
        printf 'git не установлен'
    elif [[ ! -d "$path" ]]; then
        printf 'каталог не найден: %s' "$path"
    elif revision=$(git -C "$path" rev-parse --verify HEAD 2>/dev/null); then
        printf '%s' "$revision"
    else
        printf 'Git-коммит не найден: %s' "$path"
    fi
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

desktop_theme() {
    local desktop=${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-}}
    local theme=''
    local config_file

    case "${desktop,,}" in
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

    # Fallback for environments that expose the GTK theme through GNOME schemas.
    if [[ -z "$theme" ]]; then
        theme=$(get_gsetting org.gnome.desktop.interface gtk-theme 2>/dev/null || true)
    fi

    if [[ -n "$theme" ]]; then
        printf '%s' "$theme"
    else
        printf 'не удалось определить'
    fi
}

graphics_session() {
    local session_type=${XDG_SESSION_TYPE:-}

    if [[ -z "$session_type" ]]; then
        if [[ -n ${WAYLAND_DISPLAY:-} ]]; then
            session_type=wayland
        elif [[ -n ${DISPLAY:-} ]]; then
            session_type=x11
        else
            session_type='не определена'
        fi
    fi

    case "${session_type,,}" in
        wayland) printf 'Wayland' ;;
        x11|xorg) printf 'X11' ;;
        *) printf '%s' "$session_type" ;;
    esac
}

window_manager() {
    local manager=''
    local process_name display_name

    # wmctrl reports the window manager name on X11 when installed.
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

    printf 'не удалось определить'
}

os_name='не удалось определить'
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    os_name=${PRETTY_NAME:-${NAME:-$os_name}}
fi

os_bits=$(getconf LONG_BIT 2>/dev/null || true)
if [[ -z "$os_bits" ]]; then
    os_bits='не удалось определить'
else
    os_bits="${os_bits}-битная"
fi

desktop=${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-не удалось определить}}

printf 'FPC commit: %s\n' "$(git_revision "$fpc_path")"
printf 'Lazarus commit: %s\n' "$(git_revision "$lazarus_path")"
printf 'ОС: %s\n' "$os_name"
printf 'Разрядность ОС: %s\n' "$os_bits"
printf 'Тип графической сессии: %s\n' "$(graphics_session)"
printf 'Оконный менеджер/композитор: %s\n' "$(window_manager)"
printf 'Рабочий стол: %s\n' "$desktop"
printf 'Тема: %s\n' "$(desktop_theme)"
