"""Hosting the player app for browsers (FGUTableLink-Companion-Web)."""

from __future__ import annotations

import asyncio
import json
import socket
import sys
import urllib.request
from pathlib import Path

import pytest
from websockets.asyncio.client import connect
from websockets.datastructures import Headers
from websockets.http11 import Request

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from test_hub import Rig  # noqa: E402

from tablelink.server import run_server  # noqa: E402
from tablelink.webapp import WebApp, share_links  # noqa: E402


@pytest.fixture
def site(tmp_path):
    root = tmp_path / "web"
    (root / "canvaskit").mkdir(parents=True)
    (root / "index.html").write_text("<title>FGUTableLink</title>")
    (root / "main.dart.js").write_text("main()")
    (root / "canvaskit" / "canvaskit.wasm").write_bytes(b"\0asm")
    (tmp_path / "devices.json").write_text("{}")   # outside the web folder
    return WebApp(root)


def get(app: WebApp, path: str):
    return app.respond(Request(path, Headers()))


def test_serves_the_app_files_with_their_types(site):
    r = get(site, "/")
    assert (r.status_code, r.body) == (200, b"<title>FGUTableLink</title>")
    assert r.headers["Content-Type"].startswith("text/html")
    r = get(site, "/main.dart.js?v=3")
    assert r.status_code == 200 and r.headers["Content-Type"].startswith("text/javascript")
    r = get(site, "/canvaskit/canvaskit.wasm")
    assert r.headers["Content-Type"] == "application/wasm"
    assert r.headers["Content-Length"] == "4"


def test_nothing_outside_the_web_folder(site):
    for path in ("/../devices.json", "/%2e%2e/devices.json", "/canvaskit/../../devices.json",
                 "/missing.js", "//etc/passwd"):
        assert get(site, path).status_code == 404, path


def test_page_and_devices_share_the_port(tmp_path, site):
    """A browser gets the page; the same port still takes the app's WebSocket."""
    rig = Rig(tmp_path)
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]

    async def scenario():
        server = asyncio.create_task(run_server(rig.hub, "127.0.0.1", port, site))
        await asyncio.sleep(0.3)
        try:
            page = await asyncio.to_thread(
                lambda: urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=5).read())
            async with connect(f"ws://127.0.0.1:{port}") as ws:
                await ws.send(json.dumps({"t": "hello", "proto": 1, "device_id": "b1", "name": "Browser"}))
                reply = json.loads(await asyncio.wait_for(ws.recv(), 5))
            return page, reply
        finally:
            server.cancel()

    page, reply = asyncio.run(scenario())
    assert page == b"<title>FGUTableLink</title>"
    assert reply["t"] in ("welcome", "need_pin")


def test_share_link_is_the_home_network_address():
    assert share_links(["100.95.96.30", "192.168.1.3", "169.254.1.2"], 8765) == (
        "http://192.168.1.3:8765", ["http://100.95.96.30:8765", "http://169.254.1.2:8765"])
    assert share_links(["10.0.0.5"], 9000) == ("http://10.0.0.5:9000", [])
    assert share_links([], 8765)[0].startswith("http://(this PC")
