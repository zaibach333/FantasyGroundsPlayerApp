"""The extension can pick commands up without the Shift nudge (its fallback
wake-ups); the companion then stops waiting to tap Shift."""

from __future__ import annotations

import asyncio
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from tablelink.fgu_link import CommandInbox, OutboxReader  # noqa: E402
from tablelink.nudge import Nudger  # noqa: E402


class FakeKeys:
    """A keyboard backend that records taps; FGU is behind another window."""

    methods = ["fake"]

    def problem(self):
        return None

    def front_app(self):
        return "Music"

    def fgu_is_foreground(self):
        return self.foreground

    def user_holding_shift(self):
        return False

    background_methods = ["a", "b"]

    def __init__(self):
        self.taps = 0
        self.foreground = False
        self.posted = []
        self.reacts_to = set()      # background methods FGU "reacts" to
        self.on_react = None

    async def background_wake(self, method):
        self.posted.append(method)
        if method in self.reacts_to and self.on_react:
            self.on_react()
        return True

    def shift(self, down, method):
        if down:
            self.taps += 1


def run_briefly(nudger: Nudger, seconds=0.3):
    async def go():
        try:
            await asyncio.wait_for(nudger.run(), seconds)
        except TimeoutError:
            pass
    asyncio.run(go())


def make_nudger(caught_up):
    n = Nudger(caught_up=caught_up)
    n.backend = keys = FakeKeys()
    n.enabled = True
    n.methods = ["fake"]
    n.checking = False
    n.interval = 0.01
    return n, keys


def test_outbox_reports_which_commands_fgu_picked_up(tmp_path):
    (tmp_path / "TableLink_outbox.json").write_text(json.dumps({
        "version": 1, "session": "s", "wakeups": 0, "lastseq": 0, "commandseq": 7, "inboxsession": "abc",
        "events": []}))
    out = OutboxReader(tmp_path)
    out.poll()
    assert (out.commandseq, out.inbox_session) == (7, "abc")


def test_no_tap_once_fgu_caught_up_by_itself(tmp_path):
    inbox = CommandInbox(tmp_path)
    out = OutboxReader(tmp_path)
    n, keys = make_nudger(lambda: out.inbox_session == inbox.session and out.commandseq >= inbox.seq)
    inbox.on_write = n.request
    inbox.send({"type": "ping"})
    out.inbox_session, out.commandseq = inbox.session, inbox.seq   # FGU's fallback ran it
    keys.foreground = True
    run_briefly(n)
    assert keys.taps == 0 and not n.pending


def test_still_taps_while_fgu_has_not_caught_up(tmp_path):
    inbox = CommandInbox(tmp_path)
    out = OutboxReader(tmp_path)
    n, keys = make_nudger(lambda: out.inbox_session == inbox.session and out.commandseq >= inbox.seq)
    inbox.on_write = n.request
    out.inbox_session, out.commandseq = "an older companion run", 99
    inbox.send({"type": "ping"})
    keys.foreground = True
    run_briefly(n)
    assert keys.taps == 1


def background_rig(tmp_path, monkeypatch, reacts_to):
    import tablelink.nudge as nudge
    monkeypatch.setattr(nudge, "CONFIRM_SECONDS", 0.1)
    inbox = CommandInbox(tmp_path)
    out = OutboxReader(tmp_path)
    n, keys = make_nudger(lambda: out.inbox_session == inbox.session and out.commandseq >= inbox.seq)
    inbox.on_write = n.request
    keys.reacts_to = set(reacts_to)

    def fgu_picks_up():
        out.inbox_session, out.commandseq = inbox.session, inbox.seq
    keys.on_react = fgu_picks_up
    return inbox, n, keys


def test_background_ping_finds_what_wakes_fgu_and_keeps_it(tmp_path, monkeypatch):
    inbox, n, keys = background_rig(tmp_path, monkeypatch, {"b"})
    inbox.send({"type": "ping"})
    run_briefly(n, 0.5)
    assert keys.posted == ["a", "b"] and n.background_method == "b"
    assert not n.pending and keys.taps == 0          # FGU stayed in the background
    n._background_next = 0
    inbox.send({"type": "ping"})
    run_briefly(n, 0.3)
    assert keys.posted == ["a", "b", "b"]            # straight to what worked


def test_nothing_wakes_fgu_in_the_background(tmp_path, monkeypatch):
    inbox, n, keys = background_rig(tmp_path, monkeypatch, set())
    inbox.send({"type": "ping"})
    run_briefly(n, 0.5)
    assert keys.posted == ["a", "b"] and n.background_method is None
    assert n.pending and keys.taps == 0              # waits for FGU to be in front
    keys.foreground = True
    run_briefly(n, 0.2)
    assert keys.taps == 1
