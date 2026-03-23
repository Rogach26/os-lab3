#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${WATCHER_CONFIG:-$SCRIPT_DIR/../conf/watcher.conf}"
SCRIPT_PATH="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
PID_FILE="$SCRIPT_DIR/../run/watcher.pid"
ACTION="${1:-foreground}"

if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "Config file not found"
    exit 1
fi

source "$CONFIG_FILE"

level_to_num() {
    case "$1" in
        EMERG)   echo 0 ;;
        ALERT)   echo 1 ;;
        CRIT)    echo 2 ;;
        ERR)     echo 3 ;;
        WARNING) echo 4 ;;
        NOTICE)  echo 5 ;;
        INFO)    echo 6 ;;
        DEBUG)   echo 7 ;;
        *)
            return 1
            ;;
    esac
}

if ! level_to_num "$LOG_LEVEL" >/dev/null; then
    echo "Invalid LOG_LEVEL in config"
    exit 1
fi

mkdir -p "$(dirname "$FIFO_PATH")"
mkdir -p "$(dirname "$LOG_FILE")"
mkdir -p "$(dirname "$PID_FILE")"

should_log() {
    local message_level="$1"
    [[ "$(level_to_num "$message_level")" -le "$(level_to_num "$LOG_LEVEL")" ]]
}

log_msg() {
    local level="$1"

    if ! level_to_num "$level" >/dev/null; then
        echo "Invalid message level"
        return 1
    fi

    shift
    local message="$*"

    if ! should_log "$level"; then
        return 0
    fi

    printf '%s [%s] pid=%s %s\n' \
        "$(date '+%Y-%m-%d %H:%M:%S')" \
        "$level" \
        "$$" \
        "$message" >> "$LOG_FILE"
}

is_running() {
    if [[ ! -f "$PID_FILE" ]]; then
        return 1
    fi

    local pid
    pid="$(cat "$PID_FILE" 2>/dev/null)"

    if [[ -z "$pid" ]]; then
        rm -f "$PID_FILE"
        return 1
    fi

    if kill -0 "$pid" 2>/dev/null; then
        return 0
    fi

    rm -f "$PID_FILE"
    return 1
}

print_status_snapshot() {
    log_msg "INFO" \
        "status events_total=$events_total fifo_messages_total=$fifo_messages_total empty_messages_total=$empty_messages_total started_at=\"$started_at\""
}

case "$ACTION" in
    start)
        if is_running; then
            echo "Watcher already running with PID $(cat "$PID_FILE")"
            exit 1
        fi

        nohup "$SCRIPT_PATH" foreground >/dev/null 2>&1 &
        echo "$!" > "$PID_FILE"
        echo "Watcher started with PID $!"
        exit 0
        ;;
    stop)
        if ! is_running; then
            echo "Watcher is not running"
            exit 1
        fi

        kill -TERM "$(cat "$PID_FILE")"
        echo "Stop signal sent"
        exit 0
        ;;
    status)
        if is_running; then
            echo "Watcher is running with PID $(cat "$PID_FILE")"
        else
            echo "Watcher is not running"
        fi
        exit 0
        ;;
    foreground)
        ;;
    *)
        echo "Wrong action"
        exit 1
        ;;
esac

terminate_requested=0
reload_requested=0
status_requested=0
rotate_requested=0

trap 'terminate_requested=1' TERM INT
trap 'reload_requested=1' HUP
trap 'status_requested=1' USR1
trap 'rotate_requested=1' USR2

if [[ -e "$FIFO_PATH" && ! -p "$FIFO_PATH" ]]; then
    rm -f "$FIFO_PATH"
fi

if [[ ! -p "$FIFO_PATH" ]]; then
    mkfifo "$FIFO_PATH"
    log_msg "INFO" "fifo created path=\"$FIFO_PATH\""
fi

events_total=0
fifo_messages_total=0
empty_messages_total=0
started_at="$(date '+%Y-%m-%d %H:%M:%S')"

log_msg "INFO" \
    "watcher started mode=foreground fifo=\"$FIFO_PATH\" log=\"$LOG_FILE\" poll_interval=$POLL_INTERVAL log_level=$LOG_LEVEL"

exec 3<>"$FIFO_PATH"

while true; do
    if (( terminate_requested )); then
        break
    fi

    if (( reload_requested )); then
        reload_requested=0

        if [[ -f "$CONFIG_FILE" ]]; then
            old_log_level="$LOG_LEVEL"
            source "$CONFIG_FILE"

            if level_to_num "$LOG_LEVEL" >/dev/null; then
                log_msg "INFO" "configuration reloaded"
            else
                LOG_LEVEL="$old_log_level"
                log_msg "ERR" "invalid LOG_LEVEL after reload, fallback to $old_log_level"
            fi
        else
            log_msg "ERR" "config file not found during reload"
        fi
    fi

    if (( status_requested )); then
        status_requested=0
        print_status_snapshot
    fi

    if (( rotate_requested )); then
        rotate_requested=0

        if [[ -f "$LOG_FILE" ]]; then
            mv "$LOG_FILE" "$LOG_FILE.old"
        fi

        log_msg "NOTICE" "log rotated"
    fi

    if IFS= read -r -t "$POLL_INTERVAL" line <&3; then
        fifo_messages_total=$((fifo_messages_total + 1))

        if [[ -z "$line" ]]; then
            empty_messages_total=$((empty_messages_total + 1))
            log_msg "WARNING" "empty fifo message ignored"
            continue
        fi

        case "$line" in
            STATUS)
                print_status_snapshot
                ;;
            *)
                events_total=$((events_total + 1))
                log_msg "INFO" "event source=fifo payload=\"$line\""
                ;;
        esac
    fi
done

log_msg "INFO" "watcher stopping gracefully"
exec 3>&-
if [[ -f "$PID_FILE" ]] && [[ "$(cat "$PID_FILE" 2>/dev/null)" == "$$" ]]; then
    rm -f "$PID_FILE"
fi
log_msg "INFO" "watcher stopped"