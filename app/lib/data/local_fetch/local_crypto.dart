// Minimal pure-Dart cryptographic helpers for the local RSSHub spike tool.
//
// The prototype intentionally avoids adding pub dependencies so it can be run
// with a bare Dart SDK. For production app integration prefer `package:crypto`.

import 'dart:convert';
import 'dart:typed_data';

String toHex(List<int> bytes) {
  final out = StringBuffer();
  for (final b in bytes) {
    out.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return out.toString();
}

int _u32(int v) => v & 0xFFFFFFFF;

int _rotl32(int x, int n) => _u32((_u32(x) << n) | (_u32(x) >> (32 - n)));

int _rotr32(int x, int n) => _u32((_u32(x) >> n) | (_u32(x) << (32 - n)));

const List<int> _md5Shift = [
  7,
  12,
  17,
  22,
  7,
  12,
  17,
  22,
  7,
  12,
  17,
  22,
  7,
  12,
  17,
  22,
  5,
  9,
  14,
  20,
  5,
  9,
  14,
  20,
  5,
  9,
  14,
  20,
  5,
  9,
  14,
  20,
  4,
  11,
  16,
  23,
  4,
  11,
  16,
  23,
  4,
  11,
  16,
  23,
  4,
  11,
  16,
  23,
  6,
  10,
  15,
  21,
  6,
  10,
  15,
  21,
  6,
  10,
  15,
  21,
  6,
  10,
  15,
  21,
];

const List<int> _md5K = [
  0xd76aa478,
  0xe8c7b756,
  0x242070db,
  0xc1bdceee,
  0xf57c0faf,
  0x4787c62a,
  0xa8304613,
  0xfd469501,
  0x698098d8,
  0x8b44f7af,
  0xffff5bb1,
  0x895cd7be,
  0x6b901122,
  0xfd987193,
  0xa679438e,
  0x49b40821,
  0xf61e2562,
  0xc040b340,
  0x265e5a51,
  0xe9b6c7aa,
  0xd62f105d,
  0x02441453,
  0xd8a1e681,
  0xe7d3fbc8,
  0x21e1cde6,
  0xc33707d6,
  0xf4d50d87,
  0x455a14ed,
  0xa9e3e905,
  0xfcefa3f8,
  0x676f02d9,
  0x8d2a4c8a,
  0xfffa3942,
  0x8771f681,
  0x6d9d6122,
  0xfde5380c,
  0xa4beea44,
  0x4bdecfa9,
  0xf6bb4b60,
  0xbebfbc70,
  0x289b7ec6,
  0xeaa127fa,
  0xd4ef3085,
  0x04881d05,
  0xd9d4d039,
  0xe6db99e5,
  0x1fa27cf8,
  0xc4ac5665,
  0xf4292244,
  0x432aff97,
  0xab9423a7,
  0xfc93a039,
  0x655b59c3,
  0x8f0ccc92,
  0xffeff47d,
  0x85845dd1,
  0x6fa87e4f,
  0xfe2ce6e0,
  0xa3014314,
  0x4e0811a1,
  0xf7537e82,
  0xbd3af235,
  0x2ad7d2bb,
  0xeb86d391,
];

Uint8List md5Bytes(List<int> input) {
  final msg = List<int>.from(input);
  final bitLen = msg.length * 8;
  msg.add(0x80);
  while (msg.length % 64 != 56) {
    msg.add(0);
  }
  for (var i = 0; i < 8; i++) {
    msg.add((bitLen >> (8 * i)) & 0xff);
  }

  var a0 = 0x67452301;
  var b0 = 0xefcdab89;
  var c0 = 0x98badcfe;
  var d0 = 0x10325476;
  final m = List<int>.filled(16, 0);

  for (var chunk = 0; chunk < msg.length; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      final j = chunk + i * 4;
      m[i] = _u32(
        msg[j] | (msg[j + 1] << 8) | (msg[j + 2] << 16) | (msg[j + 3] << 24),
      );
    }
    var a = a0;
    var b = b0;
    var c = c0;
    var d = d0;
    for (var i = 0; i < 64; i++) {
      int f;
      int g;
      if (i < 16) {
        f = _u32((b & c) | ((~b) & d));
        g = i;
      } else if (i < 32) {
        f = _u32((d & b) | ((~d) & c));
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = _u32(b ^ c ^ d);
        g = (3 * i + 5) % 16;
      } else {
        f = _u32(c ^ (b | (~d)));
        g = (7 * i) % 16;
      }
      final tmp = d;
      d = c;
      c = b;
      b = _u32(b + _rotl32(_u32(a + f + _md5K[i] + m[g]), _md5Shift[i]));
      a = tmp;
    }
    a0 = _u32(a0 + a);
    b0 = _u32(b0 + b);
    c0 = _u32(c0 + c);
    d0 = _u32(d0 + d);
  }

  final out = Uint8List(16);
  void writeWord(int off, int word) {
    out[off] = word & 0xff;
    out[off + 1] = (word >> 8) & 0xff;
    out[off + 2] = (word >> 16) & 0xff;
    out[off + 3] = (word >> 24) & 0xff;
  }

  writeWord(0, a0);
  writeWord(4, b0);
  writeWord(8, c0);
  writeWord(12, d0);
  return out;
}

String md5Hex(String input) => toHex(md5Bytes(utf8.encode(input)));

const List<int> _sha256K = [
  0x428a2f98,
  0x71374491,
  0xb5c0fbcf,
  0xe9b5dba5,
  0x3956c25b,
  0x59f111f1,
  0x923f82a4,
  0xab1c5ed5,
  0xd807aa98,
  0x12835b01,
  0x243185be,
  0x550c7dc3,
  0x72be5d74,
  0x80deb1fe,
  0x9bdc06a7,
  0xc19bf174,
  0xe49b69c1,
  0xefbe4786,
  0x0fc19dc6,
  0x240ca1cc,
  0x2de92c6f,
  0x4a7484aa,
  0x5cb0a9dc,
  0x76f988da,
  0x983e5152,
  0xa831c66d,
  0xb00327c8,
  0xbf597fc7,
  0xc6e00bf3,
  0xd5a79147,
  0x06ca6351,
  0x14292967,
  0x27b70a85,
  0x2e1b2138,
  0x4d2c6dfc,
  0x53380d13,
  0x650a7354,
  0x766a0abb,
  0x81c2c92e,
  0x92722c85,
  0xa2bfe8a1,
  0xa81a664b,
  0xc24b8b70,
  0xc76c51a3,
  0xd192e819,
  0xd6990624,
  0xf40e3585,
  0x106aa070,
  0x19a4c116,
  0x1e376c08,
  0x2748774c,
  0x34b0bcb5,
  0x391c0cb3,
  0x4ed8aa4a,
  0x5b9cca4f,
  0x682e6ff3,
  0x748f82ee,
  0x78a5636f,
  0x84c87814,
  0x8cc70208,
  0x90befffa,
  0xa4506ceb,
  0xbef9a3f7,
  0xc67178f2,
];

Uint8List sha256Bytes(List<int> input) {
  final msg = List<int>.from(input);
  final bitLen = msg.length * 8;
  msg.add(0x80);
  while (msg.length % 64 != 56) {
    msg.add(0);
  }
  for (var i = 7; i >= 0; i--) {
    msg.add((bitLen >> (8 * i)) & 0xff);
  }

  var h0 = 0x6a09e667;
  var h1 = 0xbb67ae85;
  var h2 = 0x3c6ef372;
  var h3 = 0xa54ff53a;
  var h4 = 0x510e527f;
  var h5 = 0x9b05688c;
  var h6 = 0x1f83d9ab;
  var h7 = 0x5be0cd19;
  final w = List<int>.filled(64, 0);

  for (var chunk = 0; chunk < msg.length; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      final j = chunk + i * 4;
      w[i] = _u32(
        (msg[j] << 24) | (msg[j + 1] << 16) | (msg[j + 2] << 8) | msg[j + 3],
      );
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _u32(
        _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3),
      );
      final s1 = _u32(
        _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10),
      );
      w[i] = _u32(w[i - 16] + s0 + w[i - 7] + s1);
    }
    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;
    var f = h5;
    var g = h6;
    var h = h7;
    for (var i = 0; i < 64; i++) {
      final s1 = _u32(_rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25));
      final ch = _u32((e & f) ^ ((~e) & g));
      final temp1 = _u32(h + s1 + ch + _sha256K[i] + w[i]);
      final s0 = _u32(_rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22));
      final maj = _u32((a & b) ^ (a & c) ^ (b & c));
      final temp2 = _u32(s0 + maj);
      h = g;
      g = f;
      f = e;
      e = _u32(d + temp1);
      d = c;
      c = b;
      b = a;
      a = _u32(temp1 + temp2);
    }
    h0 = _u32(h0 + a);
    h1 = _u32(h1 + b);
    h2 = _u32(h2 + c);
    h3 = _u32(h3 + d);
    h4 = _u32(h4 + e);
    h5 = _u32(h5 + f);
    h6 = _u32(h6 + g);
    h7 = _u32(h7 + h);
  }

  final out = Uint8List(32);
  final hs = [h0, h1, h2, h3, h4, h5, h6, h7];
  for (var i = 0; i < 8; i++) {
    out[i * 4] = (hs[i] >> 24) & 0xff;
    out[i * 4 + 1] = (hs[i] >> 16) & 0xff;
    out[i * 4 + 2] = (hs[i] >> 8) & 0xff;
    out[i * 4 + 3] = hs[i] & 0xff;
  }
  return out;
}

String sha256Hex(String input) => toHex(sha256Bytes(utf8.encode(input)));

Uint8List hmacSha256Bytes(List<int> key, List<int> data) {
  var k = List<int>.from(key);
  if (k.length > 64) {
    k = sha256Bytes(k);
  }
  final oKey = List<int>.filled(64, 0x5c);
  final iKey = List<int>.filled(64, 0x36);
  for (var i = 0; i < k.length; i++) {
    iKey[i] ^= k[i];
    oKey[i] ^= k[i];
  }
  final inner = sha256Bytes([...iKey, ...data]);
  return sha256Bytes([...oKey, ...inner]);
}

String hmacSha256Hex(List<int> key, List<int> data) =>
    toHex(hmacSha256Bytes(key, data));

/// Self-test used by the CLI before doing network work.
void selfTestCrypto() {
  void check(bool condition, String name) {
    if (!condition) throw StateError('crypto self-test failed: $name');
  }

  check(md5Hex('abc') == '900150983cd24fb0d6963f7d28e17f72', 'md5');
  check(
    sha256Hex('abc') ==
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    'sha256',
  );
  check(
    sha256Hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq') ==
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    'sha256 multi-block',
  );
  check(
    hmacSha256Hex(
          utf8.encode('key'),
          utf8.encode('The quick brown fox jumps over the lazy dog'),
        ) ==
        'f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8',
    'hmac-sha256',
  );
}
