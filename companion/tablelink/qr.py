"""A small QR code encoder, so the -Web companion can show its share link as
a code players scan with their phone camera. No extra library.

Byte mode, error correction level M, versions 1-6 (up to 106 bytes: plenty
for http://<address>:<port>). Follows ISO/IEC 18004 (structure after
Project Nayuki's reference encoder).
"""

from __future__ import annotations

import os
import sys

# version: (error correction codewords per block, number of blocks), level M.
# All blocks are the same size for versions 1-6.
_EC_M = {1: (10, 1), 2: (16, 1), 3: (26, 1), 4: (18, 2), 5: (24, 2), 6: (16, 4)}
_FORMAT_M = 0b00   # level M's format bits


def _total_codewords(version: int) -> int:
    return {1: 26, 2: 44, 3: 70, 4: 100, 5: 134, 6: 172}[version]


def _gf_mul(x: int, y: int) -> int:
    z = 0
    for i in reversed(range(8)):
        z = (z << 1) ^ ((z >> 7) * 0x11D)
        z ^= ((y >> i) & 1) * x
    return z


def _rs_divisor(degree: int) -> list[int]:
    result = [0] * (degree - 1) + [1]
    root = 1
    for _ in range(degree):
        for j in range(degree):
            result[j] = _gf_mul(result[j], root)
            if j + 1 < degree:
                result[j] ^= result[j + 1]
        root = _gf_mul(root, 0x02)
    return result


def _rs_remainder(data: list[int], divisor: list[int]) -> list[int]:
    result = [0] * len(divisor)
    for b in data:
        factor = b ^ result.pop(0)
        result.append(0)
        for i, coef in enumerate(divisor):
            result[i] ^= _gf_mul(coef, factor)
    return result


def _codewords(text: bytes) -> tuple[int, list[int]]:
    """(version, all codewords with error correction, interleaved)."""
    for version, (ec_len, blocks) in _EC_M.items():
        data_len = _total_codewords(version) - ec_len * blocks
        if 4 + 8 + 8 * len(text) <= data_len * 8:
            break
    else:
        raise ValueError("text too long for a QR code here")
    bits: list[int] = []

    def put(value: int, n: int) -> None:
        bits.extend((value >> i) & 1 for i in reversed(range(n)))

    put(0b0100, 4)            # byte mode
    put(len(text), 8)
    for b in text:
        put(b, 8)
    put(0, min(4, data_len * 8 - len(bits)))
    put(0, -len(bits) % 8)
    data = [int("".join(map(str, bits[i:i + 8])), 2) for i in range(0, len(bits), 8)]
    pad = 0xEC
    while len(data) < data_len:
        data.append(pad)
        pad ^= 0xEC ^ 0x11

    per_block = data_len // blocks
    divisor = _rs_divisor(ec_len)
    data_blocks = [data[i * per_block:(i + 1) * per_block] for i in range(blocks)]
    ec_blocks = [_rs_remainder(b, divisor) for b in data_blocks]
    out = [b[i] for i in range(per_block) for b in data_blocks]
    out += [b[i] for i in range(ec_len) for b in ec_blocks]
    return version, out


class _Matrix:
    def __init__(self, version: int):
        self.size = 17 + 4 * version
        self.dark = [[False] * self.size for _ in range(self.size)]
        self.fixed = [[False] * self.size for _ in range(self.size)]

    def set(self, x: int, y: int, dark: bool) -> None:
        self.dark[y][x] = dark
        self.fixed[y][x] = True


def _draw_function_patterns(m: _Matrix, version: int) -> None:
    size = m.size
    for i in range(size):
        m.set(6, i, i % 2 == 0)
        m.set(i, 6, i % 2 == 0)
    for cx, cy in ((3, 3), (size - 4, 3), (3, size - 4)):
        for dy in range(-4, 5):
            for dx in range(-4, 5):
                x, y = cx + dx, cy + dy
                if 0 <= x < size and 0 <= y < size:
                    m.set(x, y, max(abs(dx), abs(dy)) not in (2, 4))
    if version >= 2:
        pos = size - 7
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                m.set(pos + dx, pos + dy, max(abs(dx), abs(dy)) != 1)
    _draw_format(m, 0)   # reserve the format areas


def _draw_format(m: _Matrix, mask: int) -> None:
    data = (_FORMAT_M << 3) | mask
    rem = data
    for _ in range(10):
        rem = (rem << 1) ^ ((rem >> 9) * 0x537)
    bits = ((data << 10) | rem) ^ 0x5412
    bit = [(bits >> i) & 1 == 1 for i in range(15)]
    size = m.size
    for i in range(6):
        m.set(8, i, bit[i])
    m.set(8, 7, bit[6])
    m.set(8, 8, bit[7])
    m.set(7, 8, bit[8])
    for i in range(9, 15):
        m.set(14 - i, 8, bit[i])
    for i in range(8):
        m.set(size - 1 - i, 8, bit[i])
    for i in range(8, 15):
        m.set(8, size - 15 + i, bit[i])
    m.set(8, size - 8, True)   # always dark


def _place_data(m: _Matrix, codewords: list[int]) -> None:
    size, i, total = m.size, 0, len(codewords) * 8
    right = size - 1
    while right >= 1:
        if right == 6:
            right = 5
        for vert in range(size):
            for j in range(2):
                x = right - j
                upward = ((right + 1) & 2) == 0
                y = size - 1 - vert if upward else vert
                if not m.fixed[y][x] and i < total:
                    m.dark[y][x] = (codewords[i >> 3] >> (7 - (i & 7))) & 1 == 1
                    i += 1
        right -= 2


_MASKS = [
    lambda x, y: (x + y) % 2 == 0,
    lambda x, y: y % 2 == 0,
    lambda x, y: x % 3 == 0,
    lambda x, y: (x + y) % 3 == 0,
    lambda x, y: (x // 3 + y // 2) % 2 == 0,
    lambda x, y: x * y % 2 + x * y % 3 == 0,
    lambda x, y: (x * y % 2 + x * y % 3) % 2 == 0,
    lambda x, y: ((x + y) % 2 + x * y % 3) % 2 == 0,
]


def _apply_mask(m: _Matrix, mask: int) -> None:
    fn = _MASKS[mask]
    for y in range(m.size):
        for x in range(m.size):
            if not m.fixed[y][x] and fn(x, y):
                m.dark[y][x] = not m.dark[y][x]


def _penalty(grid: list[list[bool]]) -> int:
    size = len(grid)
    score = 0
    lines = grid + [list(col) for col in zip(*grid)]
    finder = [True, False, True, True, True, False, True]
    for line in lines:
        run, prev = 0, None
        for v in line:
            if v == prev:
                run += 1
            else:
                if run >= 5:
                    score += run - 2
                run, prev = 1, v
        if run >= 5:
            score += run - 2
        for i in range(size - 6):
            if line[i:i + 7] == finder:
                before = line[max(0, i - 4):i]
                after = line[i + 7:i + 11]
                if (len(before) == 4 and not any(before)) or (len(after) == 4 and not any(after)) \
                        or i < 4 or i + 11 > size:
                    score += 40
    for y in range(size - 1):
        for x in range(size - 1):
            if grid[y][x] == grid[y][x + 1] == grid[y + 1][x] == grid[y + 1][x + 1]:
                score += 3
    dark = sum(map(sum, grid))
    score += abs(dark * 20 - size * size * 10) // (size * size) * 10
    return score


def qr_matrix(text: str) -> list[list[bool]]:
    """The QR code for text, as rows of modules (True = dark), without the quiet zone."""
    version, codewords = _codewords(text.encode("utf-8"))
    best, best_score = None, None
    for mask in range(8):
        m = _Matrix(version)
        _draw_function_patterns(m, version)
        _place_data(m, codewords)
        _apply_mask(m, mask)
        _draw_format(m, mask)
        score = _penalty(m.dark)
        if best_score is None or score < best_score:
            best, best_score = m.dark, score
    return best


def _ansi_ok(stream) -> bool:
    if not hasattr(stream, "isatty") or not stream.isatty():
        return False
    if os.name != "nt":
        return True
    try:   # turn on colour codes in the Windows console
        import ctypes
        kernel32 = ctypes.windll.kernel32
        handle = kernel32.GetStdHandle(-11)
        mode = ctypes.c_uint32()
        if not kernel32.GetConsoleMode(handle, ctypes.byref(mode)):
            return False
        return bool(kernel32.SetConsoleMode(handle, mode.value | 0x0004))
    except Exception:  # noqa: BLE001 - no console: no colours
        return False


def qr_text(text: str, stream=None, quiet: int = 2, indent: str = "  ") -> str | None:
    """The QR code drawn with half-block characters, two module rows per line,
    in black on white whatever the terminal's colours. None when the console
    can't show it (no terminal or no colour codes)."""
    stream = stream or sys.stdout
    if not _ansi_ok(stream):
        return None
    try:
        "▀▄█".encode(getattr(stream, "encoding", None) or "ascii")
    except (UnicodeEncodeError, LookupError):
        return None
    grid = qr_matrix(text)
    n = len(grid) + 2 * quiet
    padded = [[False] * n for _ in range(quiet)]
    padded += [[False] * quiet + row + [False] * quiet for row in grid]
    padded += [[False] * n for _ in range(quiet)]
    if len(padded) % 2:
        padded.append([False] * n)
    lines = []
    for y in range(0, len(padded), 2):
        top, bottom = padded[y], padded[y + 1]
        chars = "".join("█" if t and b else "▀" if t else "▄" if b else " " for t, b in zip(top, bottom))
        lines.append(f"{indent}\x1b[30;107m{chars}\x1b[0m")
    return "\n".join(lines)
