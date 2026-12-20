#!/usr/bin/env bash
# adb-wireless.sh — pair, connect and screen-mirror an Android phone over Wi-Fi.
#
# Uses adb (Android platform tools) and scrcpy (screen mirroring + PC control).
# Last IP/ports are remembered in ~/.config/adb-wireless/config.
#
# Android 11+ wireless debugging:
#   Phone: Settings -> Developer options -> Wireless debugging -> ON
#   1. Tap "Pair device with pairing code" and use menu option 1 (pairing port + code).
#   2. Go back to the main Wireless debugging screen and use menu option 2 or 3
#      with the IP address and port shown there (NOT the pairing port).
#
# If your phone does not have Wireless debugging pairing, connect USB once and
# use menu option 7 (adb tcpip 5555), then unplug the cable and connect.

set -u

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/adb-wireless"
CONFIG_FILE="$CONFIG_DIR/config"
SAVED_IP=""
SAVED_PORT=""
SAVED_PAIR_PORT=""
LAST_TARGET=""

# Prefer the adb bundled with the official scrcpy release (if installed), so
# the script and scrcpy always use the same adb version.
if [ -x "$HOME/.local/opt/scrcpy/scrcpy" ]; then
    PATH="$HOME/.local/opt/scrcpy:$PATH"
fi

say()  { printf '%s\n' "$*"; }
warn() { printf '! %s\n' "$*" >&2; }
die()  { printf 'x %s\n' "$*" >&2; exit 1; }

load_config() {
    [ -f "$CONFIG_FILE" ] || return 0
    # shellcheck disable=SC1090
    . "$CONFIG_FILE" 2>/dev/null || true
}

save_config() {
    mkdir -p "$CONFIG_DIR" 2>/dev/null || true
    chmod 700 "$CONFIG_DIR" 2>/dev/null || true
    {
        printf 'SAVED_IP=%q\n' "$SAVED_IP"
        printf 'SAVED_PORT=%q\n' "$SAVED_PORT"
        printf 'SAVED_PAIR_PORT=%q\n' "$SAVED_PAIR_PORT"
    } > "$CONFIG_FILE"
    chmod 600 "$CONFIG_FILE" 2>/dev/null || true
}

need_adb() {
    command -v adb >/dev/null 2>&1 ||
        die "adb not found. Install it with: sudo apt install adb"
}

need_scrcpy() {
    if ! command -v scrcpy >/dev/null 2>&1; then
        warn "scrcpy is not installed (it is not in Debian 13's apt repositories)."
        warn "Get the official Linux build from https://github.com/Genymobile/scrcpy/releases"
        warn "Extract the scrcpy-linux-x86_64-*.tar.gz into ~/.local/opt/scrcpy, then:"
        warn "  ln -s ~/.local/opt/scrcpy/scrcpy ~/.local/bin/scrcpy"
        return 1
    fi
    return 0
}

# ask "prompt" "default" -> prints the answer on stdout, prompt on stderr
ask() {
    local prompt="$1" default="${2:-}" ans=""
    if [ -n "$default" ]; then
        printf '%s [%s]: ' "$prompt" "$default" >&2
    else
        printf '%s: ' "$prompt" >&2
    fi
    IFS= read -r ans || true
    printf '%s' "${ans:-$default}"
}

valid_port() {
    case "${1:-}" in
        ''|*[!0-9]*) return 1 ;;
        *) [ "$1" -ge 1 ] && [ "$1" -le 65535 ] ;;
    esac
}

ask_required() {
    local prompt="$1" default="${2:-}" ans
    while :; do
        ans=$(ask "$prompt" "$default")
        [ -n "$ans" ] && { printf '%s' "$ans"; return 0; }
        warn "A value is required."
    done
}

ask_ip() {
    local prompt="$1" default="${2:-}" ans
    while :; do
        ans=$(ask "$prompt" "$default")
        ans=${ans//[[:space:]]/}
        [ -n "$ans" ] && { printf '%s' "$ans"; return 0; }
        warn "An IP address is required."
    done
}

ask_port() {
    local prompt="$1" default="${2:-}" ans
    while :; do
        ans=$(ask "$prompt" "$default")
        if valid_port "$ans"; then
            printf '%s' "$ans"
            return 0
        fi
        warn "Enter a port number between 1 and 65535."
        default=""
    done
}

is_connected_target() {
    adb devices 2>/dev/null |
        awk -v t="$1" 'NR > 1 && $1 == t && $2 == "device" { ok = 1 } END { exit !ok }'
}

pair_device() {
    need_adb
    local ip pport code
    ip=$(ask_ip "Phone IP address" "$SAVED_IP")
    pport=$(ask_port "Pairing port (from 'Pair device with pairing code')" "$SAVED_PAIR_PORT")
    printf 'Pairing code shown on phone: ' >&2
    IFS= read -r code || true
    code=${code//[[:space:]]/}
    [ -n "$code" ] || { warn "No pairing code entered."; return 1; }

    say "Pairing with $ip:$pport ..."
    if adb pair "$ip:$pport" "$code"; then
        SAVED_IP="$ip"
        SAVED_PAIR_PORT="$pport"
        save_config
        say ""
        say "Paired. Now go back to the main Wireless debugging screen and use the"
        say "IP address and port shown there with option 2 or 3 (that port is different)."
        return 0
    fi
    warn "Pairing failed. Check the IP, pairing port and code, and that both devices are on the same Wi-Fi."
    return 1
}

connect_device() {
    need_adb
    LAST_TARGET=""
    local ip port target
    ip=$(ask_ip "Phone IP address" "$SAVED_IP")
    port=$(ask_port "Wireless debugging port (main Wireless debugging screen)" "$SAVED_PORT")
    target="$ip:$port"

    say "Connecting to $target ..."
    adb connect "$target" || true
    sleep 1
    SAVED_IP="$ip"
    SAVED_PORT="$port"
    save_config

    if is_connected_target "$target"; then
        LAST_TARGET="$target"
        say "Connected: $target"
        return 0
    fi

    warn "Not connected yet. Check that Wireless debugging is on, the port is current,"
    warn "and the phone is on the same Wi-Fi. If the phone shows a debugging prompt, accept it."
    adb devices -l
    return 1
}

# Lists devices, picks one (optional argument forces a serial), then runs scrcpy.
mirror_device() {
    need_adb
    need_scrcpy || return 1

    local target="${1:-}"
    local -a targets=()
    local line t i choice saved

    if [ -z "$target" ]; then
        while IFS= read -r line; do
            [ -n "$line" ] && targets+=("$line")
        done < <(adb devices 2>/dev/null | awk 'NR > 1 && $2 == "device" { print $1 }')

        if [ "${#targets[@]}" -eq 0 ]; then
            warn "No authorised device is connected. Use option 3 to connect first."
            return 1
        elif [ "${#targets[@]}" -eq 1 ]; then
            target="${targets[0]}"
        else
            saved=""
            [ -n "$SAVED_IP" ] && [ -n "$SAVED_PORT" ] && saved="$SAVED_IP:$SAVED_PORT"
            if [ -n "$saved" ] && printf '%s\n' "${targets[@]}" | grep -Fxq "$saved"; then
                target="$saved"
            else
                say "Connected devices:"
                i=1
                for t in "${targets[@]}"; do
                    printf '  %d) %s\n' "$i" "$t"
                    i=$((i + 1))
                done
                choice=$(ask_required "Pick device number" "1")
                case "$choice" in
                    ''|*[!0-9]*) warn "Invalid choice."; return 1 ;;
                esac
                target="${targets[$((choice - 1))]:-}"
                [ -n "$target" ] || { warn "Invalid choice."; return 1; }
            fi
        fi
    fi

    say "Opening phone screen for $target (close the window or press Ctrl+C to stop)..."
    scrcpy -s "$target"
}

connect_and_mirror() {
    if connect_device; then
        mirror_device "$LAST_TARGET"
    fi
}

show_status() {
    need_adb
    say "adb devices:"
    adb devices -l
}

disconnect_all() {
    need_adb
    adb disconnect || true
    say "Disconnected TCP devices."
}

# Fallback for devices without the Android 11 pairing dialog: needs USB once.
legacy_tcpip() {
    need_adb
    local serial ip port=5555
    say "This option needs the phone connected by USB with USB debugging authorised."
    adb devices -l
    serial=$(adb devices 2>/dev/null |
        awk 'NR > 1 && $2 == "device" && $1 !~ /:/ { print $1; exit }')
    if [ -z "$serial" ]; then
        warn "No USB device found in 'adb devices'. Plug in USB and accept the debugging prompt first."
        return 1
    fi
    ip=$(ask_ip "Phone IP address" "$SAVED_IP")
    say "Switching $serial to TCP/IP mode on port $port ..."
    adb -s "$serial" tcpip "$port" || return 1
    sleep 1
    say "You can unplug the USB cable now."
    if adb connect "$ip:$port"; then
        sleep 1
        if is_connected_target "$ip:$port"; then
            SAVED_IP="$ip"
            SAVED_PORT="$port"
            save_config
            say "Connected: $ip:$port"
            return 0
        fi
    fi
    warn "Could not connect to $ip:$port. Check the phone's Wi-Fi IP address."
    return 1
}

menu_loop() {
    need_adb
    local choice
    while :; do
        printf '\n=== Phone over Wi-Fi (adb + scrcpy) ===\n'
        printf '  1) Pair phone (Wireless debugging pairing code; first time)\n'
        printf '  2) Connect over Wi-Fi\n'
        printf '  3) Connect and open phone screen (scrcpy)\n'
        printf '  4) Open phone screen with current connection\n'
        printf '  5) Show connected devices\n'
        printf '  6) Disconnect\n'
        printf '  7) USB fallback: adb tcpip 5555 (needs USB cable once)\n'
        printf '  0) Quit\n'
        choice=$(ask "Choose" "")
        case "$choice" in
            1) pair_device ;;
            2) connect_device ;;
            3) connect_and_mirror ;;
            4) mirror_device "" ;;
            5) show_status ;;
            6) disconnect_all ;;
            7) legacy_tcpip ;;
            0|q|Q) say "Bye."; return 0 ;;
            *) warn "Enter a number from 0 to 7." ;;
        esac
    done
}

usage() {
    cat <<'EOF'
adb-wireless.sh — pair, connect and mirror an Android phone over Wi-Fi.

Usage:
  ./adb-wireless.sh                 interactive menu (recommended)
  ./adb-wireless.sh pair            pair using Wireless debugging pairing code
  ./adb-wireless.sh connect         connect over Wi-Fi
  ./adb-wireless.sh mirror          open scrcpy for a connected device
  ./adb-wireless.sh connect-mirror  connect, then open scrcpy
  ./adb-wireless.sh status          list adb devices
  ./adb-wireless.sh disconnect      disconnect TCP devices
  ./adb-wireless.sh legacy          USB fallback: adb tcpip 5555
  ./adb-wireless.sh help

The last IP and ports you enter are remembered in:
  ~/.config/adb-wireless/config
EOF
}

load_config
case "${1:-menu}" in
    pair)           pair_device ;;
    connect)        connect_device ;;
    mirror)         mirror_device "" ;;
    connect-mirror) connect_and_mirror ;;
    status)         show_status ;;
    disconnect)     disconnect_all ;;
    legacy)         legacy_tcpip ;;
    menu)           menu_loop ;;
    help|-h|--help) usage ;;
    *)              warn "Unknown command: $1"; usage; exit 2 ;;
esac
