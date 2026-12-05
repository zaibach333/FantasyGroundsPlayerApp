"""WebSocket server for devices, plus LAN discovery.

Discovery: a device broadcasts the UDP datagram b"TABLELINK?" to port 47821;
we answer (unicast) with JSON {"tablelink":1,"name":...,"port":...}. This
needs nothing beyond plain sockets on the device, so it works on old Android
versions without extra permissions or plugins.
"""

from __future__ import annotations

import asyncio
import json
import logging
import socket

from websockets.asyncio.server import ServerConnection, serve
from websockets.exceptions import ConnectionClosed

from .hub import Client, Hub
from .webapp import WebApp

log = logging.getLogger("tablelink")

DISCOVERY_PORT = 47821
DISCOVERY_QUERY = b"TABLELINK?"
MAX_MESSAGE = 256 * 1024


class SocketClient(Client):
    def __init__(self, ws: ServerConnection):
        super().__init__()
        self.ws = ws
        self.queue: asyncio.Queue[str] = asyncio.Queue()

    def send(self, msg: dict) -> None:
        self.queue.put_nowait(json.dumps(msg, separators=(",", ":")))

    async def writer(self) -> None:
        while True:
            text = await self.queue.get()
            await self.ws.send(text)


async def handle_connection(hub: Hub, ws: ServerConnection) -> None:
    client = SocketClient(ws)
    hub.connect(client)
    writer = asyncio.create_task(client.writer())
    peer = ws.remote_address[0] if ws.remote_address else "?"
    log.debug("Connection from %s", peer)
    try:
        async for raw in ws:
            if not isinstance(raw, str):
                continue
            try:
                msg = json.loads(raw)
            except ValueError:
                continue
            if isinstance(msg, dict):
                try:
                    hub.handle(client, msg)
                except Exception:  # noqa: BLE001 - one bad message mustn't drop the device
                    log.exception("Error handling %s", msg.get("t"))
    except ConnectionClosed:
        pass
    finally:
        writer.cancel()
        hub.disconnect(client)
        if client.device:
            log.info("Device disconnected: %s", client.device.name)


async def run_server(hub: Hub, host: str, port: int, web: WebApp | None = None) -> None:
    """Devices connect here. With [web], browsers also get the player app on the same port."""
    async with serve(lambda ws: handle_connection(hub, ws), host, port, max_size=MAX_MESSAGE,
                     ping_interval=20, ping_timeout=20,
                     process_request=web.process_request if web else None):
        await asyncio.Future()


class DiscoveryProtocol(asyncio.DatagramProtocol):
    def __init__(self, name: str, port: int):
        self.reply = json.dumps({"tablelink": 1, "name": name, "port": port}).encode()
        self.transport: asyncio.DatagramTransport | None = None

    def connection_made(self, transport) -> None:
        self.transport = transport

    def datagram_received(self, data: bytes, addr) -> None:
        if data.strip() == DISCOVERY_QUERY and self.transport:
            self.transport.sendto(self.reply, addr)


async def run_discovery(name: str, ws_port: int, port: int = DISCOVERY_PORT) -> None:
    loop = asyncio.get_running_loop()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        sock.bind(("0.0.0.0", port))
    except OSError as exc:
        log.warning("LAN discovery unavailable (port %d: %s). Devices can still connect by IP address.", port, exc)
        sock.close()
        return
    await loop.create_datagram_endpoint(lambda: DiscoveryProtocol(name, ws_port), sock=sock)
    await asyncio.Future()


def local_addresses() -> list[str]:
    """Best-effort list of this PC's LAN IPv4 addresses, to show the GM."""
    addrs: list[str] = []
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))   # no packet is sent; picks the default interface
        addrs.append(s.getsockname()[0])
        s.close()
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if ip not in addrs and not ip.startswith("127."):
                addrs.append(ip)
    except OSError:
        pass
    return addrs
