#!/usr/bin/env python3
"""Toggle dock windows into a hidden workspace, preserving their home workspace."""
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys

STASH = "special:odock-stash"
THUMBNAILS = Path(os.environ.get("XDG_CACHE_HOME", str(Path.home()/".cache"))) / "odock" / "minimized"
THUMBNAIL_WIDTH = 480


def hypr(*args):
    result = subprocess.run(["hyprctl", *args], capture_output=True, text=True,
                            check=True, timeout=5)
    if result.stdout.lower().startswith("error"):
        raise RuntimeError(result.stdout.strip())
    return result.stdout


def identity(client):
    return [client.get("pid"), client.get("stableId"), client.get("initialClass")]


def selector(workspace):
    name = str(workspace["name"])
    return name if re.fullmatch(r"[0-9]+", name) else "name:" + name


def move(address, workspace):
    hypr("dispatch", "hl.dsp.window.move({ window = " +
         json.dumps("address:" + address) + ", workspace = " +
         json.dumps(workspace) + ", follow = false })")


def thumbnail_path(address):
    return THUMBNAILS / (address.lower().removeprefix("0x") + ".png")


def capture_thumbnail(client):
    """Snapshot the window while it is still on screen, for its minimized tile.

    The dock shows this file instead of a live capture: a ScreencopyView left
    pointing at a hidden window has crashed Hyprland when outputs changed.
    """
    (x, y), (width, height) = client["at"], client["size"]
    if width <= 0 or height <= 0:
        return
    THUMBNAILS.mkdir(parents=True, exist_ok=True)
    target = thumbnail_path(client["address"])
    temporary = target.with_suffix(".tmp.png")
    scale = min(1.0, THUMBNAIL_WIDTH / width)
    subprocess.run(["grim", "-g", f"{x},{y} {width}x{height}", "-s", f"{scale:.3f}",
                    "-l", "1", str(temporary)], check=True, timeout=5,
                   capture_output=True)
    temporary.replace(target)


def drop_thumbnail(address):
    thumbnail_path(address).unlink(missing_ok=True)


def focus(address):
    hypr("dispatch", "hl.dsp.focus({ window = " + json.dumps("address:" + address) + " })")


def toggle(mode, addresses, clients, active, state):
    live = {c["address"]: c for c in clients}
    # Discard closed windows, reused addresses, and windows moved out manually.
    for address in list(state):
        c = live.get(address)
        if (not c or state[address].get("identity") != identity(c)
                or c["workspace"]["name"] != STASH):
            del state[address]
            drop_thumbnail(address)
    candidates = [live[a] for a in addresses if a in live]
    if not candidates:
        return
    current = next((c for c in candidates if c["address"] == active), None)
    stashed = [c for c in candidates if c["address"] in state]
    if mode == "toggle" and current and current["workspace"]["id"] > 0:
        address = current["address"]
        state[address] = {"identity": identity(current),
                          "workspace": selector(current["workspace"])}
        try:
            capture_thumbnail(current)
        except Exception as error:
            print("odock stash: no thumbnail:", error, file=sys.stderr)
        try:
            move(address, STASH)
        except Exception:
            del state[address]
            drop_thumbnail(address)
            raise
        return
    if mode == "raise":
        visible = [c for c in candidates if c["address"] not in state]
        target = (visible or stashed)[0]
    else:
        target = stashed[0] if mode == "toggle" and stashed else candidates[0]
    address = target["address"]
    if address in state:
        move(address, state[address]["workspace"])
        del state[address]
        drop_thumbnail(address)
    focus(address)


def main():
    mode, *addresses = sys.argv[1:]
    if mode not in ("toggle", "activate", "raise") or not addresses:
        raise ValueError("expected toggle|activate|raise followed by window addresses")
    if any(not re.fullmatch(r"0x[0-9a-fA-F]+", a) for a in addresses):
        raise ValueError("invalid window address")
    directory = Path(os.environ.get("XDG_STATE_HOME", str(Path.home()/".local/state"))) / "odock"
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / "stash.json"
    with (directory / "stash.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        signature = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
        try:
            saved = json.loads(path.read_text())
            state = saved["windows"] if saved.get("session") == signature else {}
        except (OSError, ValueError, KeyError):
            state = {}
        clients = json.loads(hypr("-j", "clients"))
        active = json.loads(hypr("-j", "activewindow")).get("address", "")
        try:
            toggle(mode, addresses, clients, active, state)
        finally:
            temporary = path.with_suffix(".tmp")
            temporary.write_text(json.dumps({"session": signature, "windows": state}, indent=2) + "\n")
            temporary.replace(path)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print("odock stash:", error, file=sys.stderr)
        sys.exit(1)
