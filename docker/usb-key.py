#!/usr/bin/env python3
"""Подключение виртуального USB-ключа через QMP работающей VM."""
import argparse
import json
import socket
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("action", choices=("insert", "remove", "status"))
parser.add_argument("--socket", default="/tmp/usb-stack-qmp.sock")
args = parser.parse_args()

try:
    with socket.socket(socket.AF_UNIX) as client:
        client.settimeout(10)
        client.connect(args.socket)
        stream = client.makefile("rwb")
        json.loads(stream.readline())

        def execute(command, arguments=None):
            stream.write((json.dumps({"execute": command, "arguments": arguments or {}}) + "\n").encode())
            stream.flush()
            while True:
                reply = json.loads(stream.readline())
                if "error" in reply:
                    raise RuntimeError(reply["error"]["desc"])
                if "return" in reply:
                    return reply["return"]

        execute("qmp_capabilities")
        if args.action == "insert":
            execute("device_add", {"driver": "usb-tablet", "id": "stack-key", "bus": "xhci.0"})
            print("USB key connected; wait for guest USB enumeration")
        elif args.action == "remove":
            execute("device_del", {"id": "stack-key"})
            print("USB key removal requested; wait for guest disconnect")
        else:
            print(execute("human-monitor-command", {"command-line": "info usb"}))
except (OSError, RuntimeError, ValueError) as error:
    print(f"error: {error}", file=sys.stderr)
    sys.exit(1)
