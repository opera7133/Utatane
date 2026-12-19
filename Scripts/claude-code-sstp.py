"""Local hook example. Send just the event type to the active ghost."""
import json
import re
import socket
import sys


def notification(data):
    if len(data) > 65536:
        return None
    try:
        payload = json.loads(data)
    except (ValueError, RecursionError):
        return None
    event = payload.get("hook_event_name") if isinstance(payload, dict) else None
    if not isinstance(event, str) or not re.fullmatch("[A-Za-z][A-Za-z0-9_]{0,63}", event):
        return None
    return ("NOTIFY SSTP/1.1\r\nSender: Claude Code\r\nCharset: UTF-8\r\n"
            "Option: nobreak\r\nEvent: OnClaudeCode\r\nReference0: "
            + event + "\r\n\r\n").encode("ascii")


if __name__ == "__main__":
    message = notification(sys.stdin.buffer.read(65537))
    if message:
        try:
            with socket.create_connection(("127.0.0.1", 9801), timeout=1) as sock:
                sock.sendall(message)
                sock.recv(256)
        except OSError:
            pass
