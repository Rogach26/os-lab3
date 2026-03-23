#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/../conf/watcher.conf"

if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "Config file not found"
    exit 1
fi

source "$CONFIG_FILE"

REPORT_DIR="$BASE_DIR/reports"

mkdir -p "$REPORT_DIR"

find "$REPORT_DIR" -type f -name 'watcher-report-*.txt' -mtime +7 -delete