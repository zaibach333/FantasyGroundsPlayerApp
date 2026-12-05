"""FGUTableLink-Companion: run this on the PC that hosts Fantasy Grounds.

    FGUTableLink-Companion                    normal use (finds FGU's data folder)
    FGUTableLink-Companion --fake-fgu demo    try the app without Fantasy Grounds
    FGUTableLink-Companion --test-nudge       check that the Shift nudge reaches FGU
    FGUTableLink-Companion --test-wake        check which background pings wake FGU
"""

from __future__ import annotations

import argparse
import asyncio
import atexit
import shutil
import json
import logging
import random
import socket
import sys
import tempfile
from pathlib import Path

from tablelink import __version__
from tablelink.datadir import default_data_dir
from tablelink.devices import DeviceRegistry, config_dir
from tablelink.fake_fgu import FakeFGU, demo_party, load_campaign
from tablelink.fgu_link import CommandInbox, OutboxReader
from tablelink.hub import Hub
from tablelink.images import ImageResolver
from tablelink.nudge import Nudger, test_nudge, test_wake
from tablelink.server import DISCOVERY_PORT, local_addresses, run_discovery, run_server
from tablelink.webapp import WebApp, bundled_web_root

log = logging.getLogger("tablelink")

POLL_SECONDS = 0.05
HEARTBEAT_SECONDS = 15


def layouts_dirs() -> list[Path]:
    """Built-in layout packs, then user overrides next to the program."""
    dirs = []
    if getattr(sys, "frozen", False):
        dirs.append(Path(getattr(sys, "_MEIPASS", Path(sys.executable).parent)) / "layouts")
        dirs.append(Path(sys.executable).parent / "layouts")
    else:
        dirs.append(Path(__file__).resolve().parent.parent / "layouts")
    dirs.append(config_dir() / "layouts")
    return dirs


def load_layouts() -> dict[str, dict]:
    packs: dict[str, dict] = {}
    for d in layouts_dirs():
        if not d.is_dir():
            continue
        for f in sorted(d.glob("*.json")):
            try:
                pack = json.loads(f.read_text(encoding="utf-8"))
                packs[pack.get("id") or f.stem] = pack
            except (OSError, ValueError) as exc:
                log.warning("Skipping layout %s: %s", f, exc)
    return packs


def parse_args(argv=None):
    p = argparse.ArgumentParser(description="FGUTableLink-Companion: player devices for Fantasy Grounds Unity.")
    p.add_argument("--data-dir", type=Path, help="FGU data folder (default: found automatically)")
    p.add_argument("--port", type=int, default=8765, help="WebSocket port for devices (default 8765)")
    p.add_argument("--name", default=None, help="Name devices see when searching (default: this PC's name)")
    pin = p.add_mutually_exclusive_group()
    pin.add_argument("--pin", help="Pairing PIN new devices must enter (default: a random 4-digit PIN)")
    pin.add_argument("--no-pin", action="store_true", help="Let any device on the network pair without a PIN")
    p.add_argument("--fake-fgu", metavar="DB_XML|demo",
                   help="Run without Fantasy Grounds: simulate it from a campaign db.xml, or a demo party")
    p.add_argument("--ruleset", default="5E", help="Ruleset name the --fake-fgu simulator reports (default 5E)")
    p.add_argument("--nudge-method", help="Force one way of sending the Shift nudge")
    p.add_argument("--test-nudge", action="store_true", help="Check that the Shift nudge reaches FGU, then exit")
    p.add_argument("--test-wake", action="store_true",
                   help="Check which background pings wake FGU while it's behind other windows, then exit")
    web = p.add_mutually_exclusive_group()
    web.add_argument("--web", type=Path, metavar="DIR",
                     help="Host the player app for browsers from this web build folder (app/build/web)")
    web.add_argument("--no-web", action="store_true",
                     help="Don't host the player app for browsers (FGUTableLink-Companion-Web)")
    p.add_argument("--forget-devices", action="store_true", help="Unpair all devices, then exit")
    p.add_argument("-v", "--verbose", action="store_true")
    p.add_argument("--version", action="version", version=f"FGUTableLink-Companion {__version__}")
    return p.parse_args(argv)


async def poll_loop(hub: Hub, inbox: CommandInbox) -> None:
    beats = 0.0
    while True:
        await asyncio.sleep(POLL_SECONDS)
        try:
            hub.poll_fgu()
        except Exception:  # noqa: BLE001 - keep serving devices
            log.exception("Error reading FGU's outbox")
        beats += POLL_SECONDS
        if beats >= HEARTBEAT_SECONDS:
            beats = 0
            inbox.heartbeat()


async def main_async(args) -> int:
    fake = None
    if args.fake_fgu:
        data_dir = Path(tempfile.mkdtemp(prefix="tablelink-fake-"))
        atexit.register(shutil.rmtree, data_dir, ignore_errors=True)
        store = demo_party() if args.fake_fgu == "demo" else load_campaign(Path(args.fake_fgu))
        fake = FakeFGU(data_dir, store, ruleset=args.ruleset)
        log.info("Simulating Fantasy Grounds (%s) in %s", args.fake_fgu, data_dir)
    else:
        data_dir = args.data_dir or default_data_dir()
        if not data_dir or not Path(data_dir).is_dir():
            log.error("Can't find the Fantasy Grounds data folder. Use --data-dir.")
            return 2
    data_dir = Path(data_dir)

    outbox = OutboxReader(data_dir)
    nudger = None
    if not fake:
        nudger = Nudger(wakeups=outbox.current_wakeups, method=args.nudge_method,
                        caught_up=lambda: outbox.inbox_session == inbox.session and outbox.commandseq >= inbox.seq)
    inbox = CommandInbox(data_dir, on_write=nudger.request if nudger else None)

    if args.test_nudge:
        return await test_nudge(outbox, method=args.nudge_method)
    if args.test_wake:
        return await test_wake(outbox, inbox)

    registry = DeviceRegistry(config_dir() / "devices.json")
    if args.forget_devices:
        for d in list(registry.devices):
            registry.forget(d)
        print("All devices unpaired.")
        return 0

    pin = None if args.no_pin else (args.pin or f"{random.randint(0, 9999):04d}")
    name = args.name or socket.gethostname()
    layouts = load_layouts()
    images = ImageResolver(data_dir)
    if fake and args.fake_fgu != "demo":
        # Simulating a real campaign: show its portraits/tokens from the real data folder
        # (<data>/campaigns/<name>/db.xml).
        campaign_dir = Path(args.fake_fgu).resolve().parent
        images = ImageResolver(campaign_dir.parent.parent)
        images.set_campaign(campaign_dir.name)
    hub = Hub(inbox, outbox, registry, layouts, pin=pin, server_name=name, images=images)
    web_root = None if args.no_web else (args.web or bundled_web_root())
    if web_root and not (Path(web_root) / "index.html").is_file():
        log.error("No web app in %s (build it with: flutter build web)", web_root)
        return 2
    web = WebApp(Path(web_root)) if web_root else None
    inbox.heartbeat()

    print(f"\nFGUTableLink-Companion {__version__}  -  '{name}'")
    print(f"  FGU data folder : {data_dir}")
    addrs = ", ".join(f"{a}:{args.port}" for a in local_addresses()) or f"(this PC):{args.port}"
    print(f"  Devices connect : {addrs}")
    if web:
        links = "  ".join(f"http://{a}:{args.port}" for a in local_addresses()) or f"http://(this PC):{args.port}"
        print(f"  Browsers open   : {links}")
    print(f"  Pairing PIN     : {pin if pin else 'not required'}")
    print(f"  Layout packs    : {', '.join(sorted(layouts)) or 'none found'}")
    print(f"  Paired devices  : {len(registry.devices)}")
    if not fake:
        print("  In FGU: enable the 'TableLink Player Devices' extension, load the campaign,")
        print("  and keep FGU as the active window during play so device actions arrive.")
    print("  Press Ctrl+C to stop.\n")

    tasks = [
        asyncio.create_task(run_server(hub, "0.0.0.0", args.port, web)),
        asyncio.create_task(run_discovery(name, args.port, DISCOVERY_PORT)),
        asyncio.create_task(poll_loop(hub, inbox)),
    ]
    if fake:
        tasks.append(asyncio.create_task(fake.run()))
    if nudger:
        tasks.append(asyncio.create_task(nudger.run()))
    try:
        await asyncio.gather(*tasks)
    finally:
        inbox.stop()
    return 0


def main(argv=None) -> int:
    args = parse_args(argv)
    try:
        sys.stdout.reconfigure(line_buffering=True)   # show the banner even when piped/logged
    except (AttributeError, ValueError):
        pass
    logging.basicConfig(level=logging.DEBUG if args.verbose else logging.INFO,
                        format="%(asctime)s %(message)s", datefmt="%H:%M:%S")
    logging.getLogger("websockets").setLevel(logging.WARNING)
    try:
        return asyncio.run(main_async(args))
    except KeyboardInterrupt:
        return 0
    except OSError as exc:
        log.error("%s", exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
