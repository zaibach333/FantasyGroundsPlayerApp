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

    def __init__(self):
        self.taps = 0
        self.foreground = False

    def problem(self):
        return None

    def front_app(self):
        return "Music"

    def fgu_is_foreground(self):
        return self.foreground

    def user_holding_shift(self):
        return False

    mouse = False

    def mouse_down(self):
        return self.mouse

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
    n.settle = 0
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


def nudge_rig(tmp_path, monkeypatch, fgu_reacts):
    """FGU in front; its wake-up count goes up on a tap only if fgu_reacts."""
    import tablelink.nudge as nudge
    monkeypatch.setattr(nudge, "CONFIRM_SECONDS", 0.05)
    inbox = CommandInbox(tmp_path)
    wakeups = [0]
    n, keys = make_nudger(lambda: False)
    n.wakeups = lambda: wakeups[0]
    shift = keys.shift

    def tap(down, method):
        shift(down, method)
        if not down and fgu_reacts:
            wakeups[0] += 1
    keys.shift = tap
    inbox.on_write = n.request
    keys.foreground = True
    return inbox, n, keys


def test_a_lost_tap_is_tried_again(tmp_path, monkeypatch):
    inbox, n, keys = nudge_rig(tmp_path, monkeypatch, fgu_reacts=False)
    inbox.send({"type": "ping"})
    run_briefly(n, 1.0)
    assert keys.taps == 3 and not n.pending   # then it waits for the next command or focus


def test_a_confirmed_tap_is_enough(tmp_path, monkeypatch):
    inbox, n, keys = nudge_rig(tmp_path, monkeypatch, fgu_reacts=True)
    inbox.send({"type": "ping"})
    run_briefly(n, 0.5)
    assert keys.taps == 1


def test_no_tap_mid_click_or_right_after_fgu_comes_to_the_front(tmp_path, monkeypatch):
    inbox, n, keys = nudge_rig(tmp_path, monkeypatch, fgu_reacts=True)
    keys.mouse = True                          # the click that brought FGU forward
    inbox.send({"type": "ping"})
    run_briefly(n, 0.2)
    assert keys.taps == 0
    keys.mouse = False
    n.settle = 0.3
    n._front_since = None
    run_briefly(n, 0.15)                       # FGU only just in front
    assert keys.taps == 0
    run_briefly(n, 0.4)
    assert keys.taps == 1
