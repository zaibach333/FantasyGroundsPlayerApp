"""QR code of the -Web companion's share link (console and app)."""

from __future__ import annotations

import hashlib
import io
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from test_hub import Rig, last  # noqa: E402

from tablelink.qr import qr_matrix, qr_text  # noqa: E402


def fingerprint(grid):
    return hashlib.sha256("".join("1" if v else "0" for row in grid for v in row).encode()).hexdigest()[:16]


def test_codes_match_the_ones_checked_with_a_real_decoder():
    # Decoded with OpenCV when written (every mask, versions 1-6); this keeps them that way.
    assert fingerprint(qr_matrix("http://192.168.1.3:8765")) == "a6520e8251312fb6"
    assert fingerprint(qr_matrix("http://172.16.254.123:65535")) == "a8dd590c1031b7bc"


@pytest.mark.parametrize("text, version", [("hi", 1), ("http://192.168.1.3:8765", 2),
                                           ("http://172.16.254.123:65535", 3), ("x" * 100, 6)])
def test_structure(text, version):
    g = qr_matrix(text)
    size = 17 + 4 * version
    assert len(g) == size and all(len(row) == size for row in g)
    for cx, cy in ((0, 0), (size - 7, 0), (0, size - 7)):        # finder patterns
        assert all(g[cy][cx + i] and g[cy + 6][cx + i] and g[cy + i][cx] and g[cy + i][cx + 6] for i in range(7))
        assert all(g[cy + 2 + i][cx + 2 + j] for i in range(3) for j in range(3))
    first = [g[8][i] for i in (0, 1, 2, 3, 4, 5, 7)]                # the two copies of the format bits
    second = [g[size - 1 - i][8] for i in range(7)]
    assert first == second
    assert g[size - 8][8]                                           # the dark module


def test_too_long():
    with pytest.raises(ValueError):
        qr_matrix("x" * 200)


def test_no_qr_without_a_terminal():
    assert qr_text("http://192.168.1.3:8765", stream=io.StringIO()) is None


def test_apps_get_the_share_link_only_from_the_web_companion(tmp_path):
    rig = Rig(tmp_path)
    rig.step()
    assert "share" not in last(rig.client(), "welcome")["server"]
    rig.hub.share_url = "http://192.168.1.3:8765"
    assert last(rig.client(), "welcome")["server"]["share"] == "http://192.168.1.3:8765"
