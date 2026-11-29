"""Type into the web page open on Ori, from your laptop over SSH.

  ori-type                 asks what to type (hidden, good for passwords)
  ori-type you@mail.com    types that
  ori-type --enter ...     presses Enter afterwards
Tap the text box on Ori's screen first, so it has focus.
"""
import getpass
import sys

from ori.core import config
from ori.core.ipc import IPCClient


def main():
    args = sys.argv[1:]
    enter = "--enter" in args
    args = [a for a in args if a != "--enter"]
    text = " ".join(args) if args else getpass.getpass("Text to type on Ori (hidden): ")
    ui = IPCClient(config.SOCKET_PATH)
    res = ui.command("web.type", text=text)
    if enter:
        ui.command("web.key", name="Enter")
    print("Typed." if res.get("ok") else "Couldn't reach Ori: " + res.get("error", ""))


if __name__ == "__main__":
    main()
