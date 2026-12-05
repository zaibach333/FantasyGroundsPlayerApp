"""Hosting the player app for browsers (the FGUTableLink-Companion-Web build).

Players open http://<this PC>:<port>/ and get the web build of the app, which
then opens its WebSocket to the same address. Plain HTTP on the LAN on
purpose: a page served over https could not open ws:// to a LAN address.

Only the web build of the companion carries the files (a "web" folder next
to the program or inside it); the regular companion never serves pages.
"""

from __future__ import annotations

import ipaddress
import logging
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

from websockets.datastructures import Headers
from websockets.http11 import Request, Response

log = logging.getLogger("tablelink")

TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".mjs": "text/javascript; charset=utf-8",
    ".json": "application/json",
    ".wasm": "application/wasm",
    ".png": "image/png",
    ".ico": "image/x-icon",
    ".svg": "image/svg+xml",
    ".otf": "font/otf",
    ".ttf": "font/ttf",
    ".woff2": "font/woff2",
    ".bin": "application/octet-stream",
    ".frag": "application/octet-stream",
}


def share_links(addresses: list[str], port: int) -> tuple[str, list[str]]:
    """(the link to give players, other links). Home-network addresses
    (192.168.x, 10.x, 172.16-31.x) come first; VPN, Tailscale (100.64/10) and
    link-local addresses are only "other": players on the Wi-Fi can't use them."""
    def home(a: str) -> bool:
        try:
            ip = ipaddress.ip_address(a)
        except ValueError:
            return False
        return ip.is_private and not ip.is_link_local and not ip.is_loopback
    ordered = [a for a in addresses if home(a)] + [a for a in addresses if not home(a)]
    links = [f"http://{a}:{port}" for a in ordered]
    if not links:
        return f"http://(this PC's address):{port}", []
    return links[0], links[1:]


def bundled_web_root() -> Path | None:
    """The web app shipped with this program, if this is the web build."""
    if not getattr(sys, "frozen", False):
        return None   # from source: pass --web app/build/web
    for d in (Path(getattr(sys, "_MEIPASS", "")) / "web", Path(sys.executable).parent / "web"):
        if (d / "index.html").is_file():
            return d
    return None


class WebApp:
    """Serves the files of a Flutter web build, read-only, from one folder."""

    def __init__(self, root: Path):
        self.root = root.resolve()

    def _file(self, url_path: str) -> Path | None:
        rel = unquote(urlsplit(url_path).path).lstrip("/") or "index.html"
        try:
            f = (self.root / rel).resolve()
        except (OSError, ValueError):
            return None
        if not f.is_relative_to(self.root):
            return None   # ../ tricks
        if f.is_dir():
            f = f / "index.html"
        return f if f.is_file() else None

    def respond(self, request: Request) -> Response:
        f = self._file(request.path)
        if f is None:
            return _response(404, "Not Found", b"Not found", "text/plain; charset=utf-8")
        try:
            body = f.read_bytes()
        except OSError:
            return _response(404, "Not Found", b"Not found", "text/plain; charset=utf-8")
        return _response(200, "OK", body, TYPES.get(f.suffix.lower(), "application/octet-stream"))

    def process_request(self, connection, request: Request) -> Response | None:
        """websockets' hook: WebSocket upgrades go on to the hub, the rest is the page."""
        if request.headers.get("Upgrade", "").lower() == "websocket":
            return None
        return self.respond(request)


def _response(status: int, reason: str, body: bytes, content_type: str) -> Response:
    headers = Headers()
    headers["Content-Type"] = content_type
    headers["Content-Length"] = str(len(body))
    headers["Cache-Control"] = "no-cache"   # an updated companion serves the new app at once
    headers["X-Content-Type-Options"] = "nosniff"
    return Response(status, reason, headers, body)
