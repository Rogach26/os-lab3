#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/../conf/watcher.conf"

if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "Config file not found"
    exit 1
fi

source "$CONFIG_FILE"

REPORT_DIR="$BASE_DIR/reports"
TIMESTAMP="$(date '+%Y-%m-%d_%H-%M-%S')"
REPORT_FILE="$REPORT_DIR/watcher-report-$TIMESTAMP.txt"

mkdir -p "$REPORT_DIR"
mkdir -p "$(dirname "$LOG_FILE")"

if [[ ! -f "$LOG_FILE" ]]; then
    {
        echo "Watcher report"
        echo "Generated at: $(date '+%Y-%m-%d %H:%M:%S')"
        echo "Log file not found: $LOG_FILE"
    } > "$REPORT_FILE"
    exit 0
fi

total_lines="$(wc -l < "$LOG_FILE")"
event_count="$(grep -c 'event source=fifo' "$LOG_FILE")"
empty_count="$(grep -c 'empty fifo message ignored' "$LOG_FILE")"
reload_count="$(grep -c 'configuration reloaded' "$LOG_FILE")"
rotate_count="$(grep -c 'log rotated' "$LOG_FILE")"
start_count="$(grep -c 'watcher started' "$LOG_FILE")"
stop_count="$(grep -c 'watcher stopped' "$LOG_FILE")"

last_start="$(grep 'watcher started' "$LOG_FILE" | tail -n 1)"
last_stop="$(grep 'watcher stopped' "$LOG_FILE" | tail -n 1)"

{
    echo "Watcher report"
    echo "Generated at: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "Log file: $LOG_FILE"
    echo
    echo "Metrics:"
    echo "  Total log lines: $total_lines"
    echo "  FIFO events: $event_count"
    echo "  Empty FIFO messages: $empty_count"
    echo "  Reload operations: $reload_count"
    echo "  Log rotations: $rotate_count"
    echo "  Start records: $start_count"
    echo "  Stop records: $stop_count"
    echo
    echo "Last records:"
    echo "  Last start: ${last_start:-not found}"
    echo "  Last stop: ${last_stop:-not found}"
} > "$REPORT_FILE"