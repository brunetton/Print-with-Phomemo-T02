#!/bin/bash

show_error() {
    echo "Error: $1"
    zenity --error --text "$1" &> /dev/null
}

# Load environment variables (resolve symlinks so .env is found next to the real script)
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
source "$SCRIPT_DIR/.env"
if [[ -z $PATH_TO_PHOMEMO_TOOLS ]]; then
    show_error "Phomemo tools path is not set."
    exit 1
fi

# Check if phomemo-filter.py exists
if [[ -e "$PATH_TO_PHOMEMO_TOOLS/tools/phomemo-filter.py" ]]; then
    PHENOMENO_FILTER_PATH="$PATH_TO_PHOMEMO_TOOLS/tools/phomemo-filter.py"
else
    show_error "Phomemo tools not found at: $PATH_TO_PHOMEMO_TOOLS"
    exit 1
fi

[[ -z $1 ]] && echo "Usage: $0 [png_file_to_print]"
file=$1

DEVICE_ADDR="BB:91:62:03:33:A9"
RFCOMM_CHANNEL=1

if ! bluetoothctl info "$DEVICE_ADDR" 2>/dev/null | grep -q "Paired: yes"; then
    msg=$(printf 'Printer T02 (%s) is not paired.\nPair it first with blueman, or:\nbluetoothctl agent KeyboardOnly\nbluetoothctl default-agent\nbluetoothctl pair %s' "$DEVICE_ADDR" "$DEVICE_ADDR")
    show_error "$msg"
    exit 1
fi

zenity --notification --window-icon=info --text "Printing in progress ..."

# Use the existing serial connection if there is one (blueman etc.),
# otherwise connect directly through a RFCOMM socket (no root needed).
rfcomm=$(rfcomm | awk '/ connected/ {gsub(":", "", $1); print $1; exit}')

# blueman 2.4+ holds /dev/rfcommN open with O_EXCL: nobody else can write to it,
# and the RFCOMM channel is busy too. Release it so we can connect ourselves.
if [[ -n $rfcomm ]] && pgrep -f "blueman-rfcomm-watche[r] /dev/$rfcomm" >/dev/null; then
    pkill -f "blueman-rfcomm-watche[r] /dev/$rfcomm"
    sleep 1
    rfcomm=""
fi

if [[ -n $rfcomm ]]; then
    "$PHENOMENO_FILTER_PATH" "$file" > /dev/$rfcomm
else
    # Some Python builds (e.g. pyenv/venv) have no Bluetooth socket support:
    # connect() then fails with "bad family". Prefer the system interpreter.
    PYTHON=""
    for candidate in /usr/bin/python3 "$(command -v python3)"; do
        if [[ -x $candidate ]] && "$candidate" -c 'import socket; socket.AF_BLUETOOTH' 2>/dev/null; then
            PYTHON=$candidate
            break
        fi
    done
    if [[ -z $PYTHON ]]; then
        show_error "No Python 3 with Bluetooth socket support found"
        exit 1
    fi
    err=$({ set -o pipefail; "$PHENOMENO_FILTER_PATH" "$file" | "$PYTHON" "$SCRIPT_DIR/rfcomm-send.py" "$DEVICE_ADDR" "$RFCOMM_CHANNEL"; } 2>&1 >/dev/null)
    if [[ $? -ne 0 ]]; then
        show_error "Could not connect to printer $DEVICE_ADDR: ${err:-unknown error}"
    fi
fi
