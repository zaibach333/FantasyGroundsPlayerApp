import 'dart:convert';

/// A small QR code encoder (no plugin), for showing the GM's share link so
/// other players can join from a browser. The same encoder as the
/// companion's tablelink/qr.py: byte mode, error correction level M,
/// versions 1-6.
///
/// Returns rows of modules (true = dark), without the quiet zone.
List<List<bool>> qrMatrix(String text) {
  final (version, codewords) = _codewords(utf8.encode(text));
  List<List<bool>>? best;
  int? bestScore;
  for (var mask = 0; mask < 8; mask++) {
    final m = _Matrix(version);
    _drawFunctionPatterns(m, version);
    _placeData(m, codewords);
    _applyMask(m, mask);
    _drawFormat(m, mask);
    final score = _penalty(m.dark);
    if (bestScore == null || score < bestScore) {
      best = m.dark;
      bestScore = score;
    }
  }
  return best!;
}

// version: (error correction codewords per block, blocks), level M.
const _ecM = {1: (10, 1), 2: (16, 1), 3: (26, 1), 4: (18, 2), 5: (24, 2), 6: (16, 4)};
const _totalCodewords = {1: 26, 2: 44, 3: 70, 4: 100, 5: 134, 6: 172};

int _gfMul(int x, int y) {
  var z = 0;
  for (var i = 7; i >= 0; i--) {
    z = ((z << 1) ^ ((z >> 7) * 0x11D)) & 0xFFF;
    z ^= ((y >> i) & 1) * x;
  }
  return z;
}

List<int> _rsDivisor(int degree) {
  final result = List<int>.filled(degree, 0);
  result[degree - 1] = 1;
  var root = 1;
  for (var k = 0; k < degree; k++) {
    for (var j = 0; j < degree; j++) {
      result[j] = _gfMul(result[j], root);
      if (j + 1 < degree) result[j] ^= result[j + 1];
    }
    root = _gfMul(root, 0x02);
  }
  return result;
}

List<int> _rsRemainder(List<int> data, List<int> divisor) {
  final result = List<int>.filled(divisor.length, 0, growable: true);
  for (final b in data) {
    final factor = b ^ result.removeAt(0);
    result.add(0);
    for (var i = 0; i < divisor.length; i++) {
      result[i] ^= _gfMul(divisor[i], factor);
    }
  }
  return result;
}

(int, List<int>) _codewords(List<int> text) {
  late int version, ecLen, blocks, dataLen;
  var found = false;
  for (final e in _ecM.entries) {
    version = e.key;
    (ecLen, blocks) = e.value;
    dataLen = _totalCodewords[version]! - ecLen * blocks;
    if (4 + 8 + 8 * text.length <= dataLen * 8) {
      found = true;
      break;
    }
  }
  if (!found) throw ArgumentError('Text too long for a QR code here');
  final bits = <int>[];
  void put(int value, int n) {
    for (var i = n - 1; i >= 0; i--) {
      bits.add((value >> i) & 1);
    }
  }

  put(0x4, 4); // byte mode
  put(text.length, 8);
  for (final b in text) {
    put(b, 8);
  }
  final room = dataLen * 8 - bits.length;
  put(0, room < 4 ? room : 4);
  put(0, (8 - bits.length % 8) % 8);
  final data = <int>[
    for (var i = 0; i < bits.length; i += 8) bits.sublist(i, i + 8).fold(0, (v, b) => (v << 1) | b),
  ];
  var pad = 0xEC;
  while (data.length < dataLen) {
    data.add(pad);
    pad ^= 0xEC ^ 0x11;
  }
  final perBlock = dataLen ~/ blocks;
  final divisor = _rsDivisor(ecLen);
  final dataBlocks = [for (var i = 0; i < blocks; i++) data.sublist(i * perBlock, (i + 1) * perBlock)];
  final ecBlocks = [for (final b in dataBlocks) _rsRemainder(b, divisor)];
  return (version, [
    for (var i = 0; i < perBlock; i++)
      for (final b in dataBlocks) b[i],
    for (var i = 0; i < ecLen; i++)
      for (final b in ecBlocks) b[i],
  ]);
}

class _Matrix {
  _Matrix(int version)
      : size = 17 + 4 * version,
        dark = List.generate(17 + 4 * version, (_) => List.filled(17 + 4 * version, false)),
        fixed = List.generate(17 + 4 * version, (_) => List.filled(17 + 4 * version, false));
  final int size;
  final List<List<bool>> dark;
  final List<List<bool>> fixed;

  void set(int x, int y, bool d) {
    dark[y][x] = d;
    fixed[y][x] = true;
  }
}

int _max(int a, int b) => a > b ? a : b;

void _drawFunctionPatterns(_Matrix m, int version) {
  final size = m.size;
  for (var i = 0; i < size; i++) {
    m.set(6, i, i % 2 == 0);
    m.set(i, 6, i % 2 == 0);
  }
  for (final (cx, cy) in [(3, 3), (size - 4, 3), (3, size - 4)]) {
    for (var dy = -4; dy <= 4; dy++) {
      for (var dx = -4; dx <= 4; dx++) {
        final x = cx + dx, y = cy + dy;
        if (x >= 0 && x < size && y >= 0 && y < size) {
          final d = _max(dx.abs(), dy.abs());
          m.set(x, y, d != 2 && d != 4);
        }
      }
    }
  }
  if (version >= 2) {
    final pos = size - 7;
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        m.set(pos + dx, pos + dy, _max(dx.abs(), dy.abs()) != 1);
      }
    }
  }
  _drawFormat(m, 0); // reserve the format areas
}

void _drawFormat(_Matrix m, int mask) {
  final data = (0 << 3) | mask; // level M = 00
  var rem = data;
  for (var i = 0; i < 10; i++) {
    rem = (rem << 1) ^ ((rem >> 9) * 0x537);
  }
  final bits = ((data << 10) | rem) ^ 0x5412;
  bool bit(int i) => (bits >> i) & 1 == 1;
  final size = m.size;
  for (var i = 0; i < 6; i++) {
    m.set(8, i, bit(i));
  }
  m.set(8, 7, bit(6));
  m.set(8, 8, bit(7));
  m.set(7, 8, bit(8));
  for (var i = 9; i < 15; i++) {
    m.set(14 - i, 8, bit(i));
  }
  for (var i = 0; i < 8; i++) {
    m.set(size - 1 - i, 8, bit(i));
  }
  for (var i = 8; i < 15; i++) {
    m.set(8, size - 15 + i, bit(i));
  }
  m.set(8, size - 8, true); // always dark
}

void _placeData(_Matrix m, List<int> codewords) {
  final size = m.size, total = codewords.length * 8;
  var i = 0;
  var right = size - 1;
  while (right >= 1) {
    if (right == 6) right = 5;
    for (var vert = 0; vert < size; vert++) {
      for (var j = 0; j < 2; j++) {
        final x = right - j;
        final upward = ((right + 1) & 2) == 0;
        final y = upward ? size - 1 - vert : vert;
        if (!m.fixed[y][x] && i < total) {
          m.dark[y][x] = (codewords[i >> 3] >> (7 - (i & 7))) & 1 == 1;
          i++;
        }
      }
    }
    right -= 2;
  }
}

bool _maskBit(int mask, int x, int y) => switch (mask) {
      0 => (x + y) % 2 == 0,
      1 => y % 2 == 0,
      2 => x % 3 == 0,
      3 => (x + y) % 3 == 0,
      4 => (x ~/ 3 + y ~/ 2) % 2 == 0,
      5 => x * y % 2 + x * y % 3 == 0,
      6 => (x * y % 2 + x * y % 3) % 2 == 0,
      _ => ((x + y) % 2 + x * y % 3) % 2 == 0,
    };

void _applyMask(_Matrix m, int mask) {
  for (var y = 0; y < m.size; y++) {
    for (var x = 0; x < m.size; x++) {
      if (!m.fixed[y][x] && _maskBit(mask, x, y)) m.dark[y][x] = !m.dark[y][x];
    }
  }
}

int _penalty(List<List<bool>> grid) {
  final size = grid.length;
  var score = 0;
  final lines = [
    ...grid,
    for (var x = 0; x < size; x++) [for (var y = 0; y < size; y++) grid[y][x]],
  ];
  const finder = [true, false, true, true, true, false, true];
  for (final line in lines) {
    var run = 0;
    bool? prev;
    for (final v in line) {
      if (v == prev) {
        run++;
      } else {
        if (run >= 5) score += run - 2;
        run = 1;
        prev = v;
      }
    }
    if (run >= 5) score += run - 2;
    for (var i = 0; i < size - 6; i++) {
      var match = true;
      for (var k = 0; k < 7; k++) {
        if (line[i + k] != finder[k]) {
          match = false;
          break;
        }
      }
      if (!match) continue;
      final before = line.sublist(i < 4 ? 0 : i - 4, i);
      final after = line.sublist(i + 7, i + 11 > size ? size : i + 11);
      if ((before.length == 4 && !before.contains(true)) ||
          (after.length == 4 && !after.contains(true)) ||
          i < 4 ||
          i + 11 > size) {
        score += 40;
      }
    }
  }
  for (var y = 0; y < size - 1; y++) {
    for (var x = 0; x < size - 1; x++) {
      final v = grid[y][x];
      if (v == grid[y][x + 1] && v == grid[y + 1][x] && v == grid[y + 1][x + 1]) score += 3;
    }
  }
  final dark = grid.fold<int>(0, (s, row) => s + row.where((v) => v).length);
  score += (dark * 20 - size * size * 10).abs() ~/ (size * size) * 10;
  return score;
}
