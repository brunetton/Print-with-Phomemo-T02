#!/usr/bin/env python3
"""Send stdin to a Bluetooth RFCOMM channel without needing root.

Usage: rfcomm-send.py <bdaddr> <channel>

The printer must already be paired/bonded (link key stored by BlueZ); no
`rfcomm bind` and no /dev/rfcommN device is needed.

AF_BLUETOOTH / BTPROTO_RFCOMM are hardcoded (31 / 3) because some Python
builds (e.g. pyenv/venv) lack those constants.
"""

import errno
import socket
import sys
import time

AF_BLUETOOTH = 31
BTPROTO_RFCOMM = 3


def connect(addr: str, channel: int, attempts: int = 20, delay: float = 1.5) -> socket.socket:
    """Connect to the RFCOMM channel, waiting if it is held by another job."""
    for attempt in range(1, attempts + 1):
        sock = socket.socket(AF_BLUETOOTH, socket.SOCK_STREAM, BTPROTO_RFCOMM)
        try:
            sock.connect((addr, channel))
            return sock
        except OSError as e:
            sock.close()
            if e.errno != errno.EBUSY or attempt == attempts:
                raise
            time.sleep(delay)
    raise AssertionError("unreachable")


def main() -> int:
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <bdaddr> <channel>", file=sys.stderr)
        return 2

    addr, channel = sys.argv[1], int(sys.argv[2])
    try:
        sock = connect(addr, channel)
    except OSError as e:
        print(e, file=sys.stderr)
        return 1
    try:
        while chunk := sys.stdin.buffer.read(4096):
            sock.sendall(chunk)
        # let the printer drain the last packets before disconnecting
        time.sleep(0.5)
    except OSError as e:
        print(e, file=sys.stderr)
        return 1
    finally:
        sock.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
