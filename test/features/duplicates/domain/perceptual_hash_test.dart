import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/duplicates/domain/entities/perceptual_hash.dart';
import 'package:media_fast_view/features/media_library/domain/entities/media_entity.dart';

/// Independent oracle: mask the xor down to 64 bits with BigInt and count
/// '1' characters in the base-2 string. No shifts, no SWAR, no popcount.
int _referenceHamming(int a, int b) {
  final x =
      (BigInt.from(a) ^ BigInt.from(b)) &
      BigInt.parse('FFFFFFFFFFFFFFFF', radix: 16);
  return x.toRadixString(2).split('').where((char) => char == '1').length;
}

void main() {
  group('hammingDistance', () {
    test('is zero for identical hashes', () {
      expect(hammingDistance(0, 0), 0);
      expect(hammingDistance(123456789, 123456789), 0);
      expect(hammingDistance(-1, -1), 0);
    });

    test('counts single-bit differences', () {
      expect(hammingDistance(0, 1), 1);
      expect(hammingDistance(0, 3), 2);
      expect(hammingDistance(0, 7), 3);
    });

    test('counts every bit when all differ', () {
      // -1 is all 64 bits set in two's complement.
      expect(hammingDistance(0, -1), 64);
    });

    test('counts the sign bit like any other', () {
      // 1 << 63 is the most-significant (sign) bit only.
      expect(hammingDistance(0, 1 << 63), 1);
      expect(hammingDistance(-1, (1 << 63)), 63);
    });

    test('is symmetric', () {
      const pairs = <List<int>>[
        [42, 99],
        [0, -1],
        [0, 1 << 63],
        [123456789, -987654321],
        [-1, 0x7FFFFFFFFFFFFFFF],
      ];
      for (final pair in pairs) {
        final forward = hammingDistance(pair[0], pair[1]);
        final backward = hammingDistance(pair[1], pair[0]);
        expect(backward, forward, reason: 'a=${pair[0]} b=${pair[1]}');
        // Both directions must also agree with the independent BigInt
        // oracle — symmetry alone would pass if both sides shared one bug.
        expect(
          forward,
          _referenceHamming(pair[0], pair[1]),
          reason: 'forward a=${pair[0]} b=${pair[1]}',
        );
        expect(
          backward,
          _referenceHamming(pair[1], pair[0]),
          reason: 'backward a=${pair[1]} b=${pair[0]}',
        );
      }
    });
  });

  group('hammingDistance matches an independent 64-bit reference', () {
    test('Hamming count matches an independent 64-bit reference', () {
      const fixed = <List<int>>[
        [0, 0],
        [0, 1],
        [0, 3],
        [0, 7],
        [0, -1], // all 64 bits differ
        [-1, -1],
        [0, 1 << 63], // sign bit only
        [-1, 1 << 63],
        [-1, 0x7FFFFFFFFFFFFFFF], // sign bit only differs
        [0x7FFFFFFFFFFFFFFF, 0],
        [-1, 0],
        [123456789, 123456789],
        [0x1234, 0x1235], // 1 bit
        [0, 0xF0F0], // 8 bits: threshold boundary probe
        [0, 0xFFF], // 12 bits: threshold boundary probe
        [0, 0xF], // 4 bits: threshold boundary probe
        [-2, -1], // single low-bit difference on all-ones
        [1 << 63, 1 << 63],
      ];
      for (final pair in fixed) {
        expect(
          hammingDistance(pair[0], pair[1]),
          _referenceHamming(pair[0], pair[1]),
          reason: 'a=${pair[0]} b=${pair[1]}',
        );
      }

      // Deterministic pseudo-random sweep across the full signed 64-bit
      // range, including negatives and sign-bit values.
      var state = 0x9E3779B97F4A7C15;
      int next() {
        state =
            (state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
            0x7FFFFFFFFFFFFFFF;
        state =
            (state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
            0x7FFFFFFFFFFFFFFF;
        final hi = state;
        state =
            (state * 0x5851F42D4C957F2D + 0x14057B7EF767814F) &
            0x7FFFFFFFFFFFFFFF;
        return ((hi << 31) ^ state) - (1 << 62);
      }

      for (var i = 0; i < 2000; i++) {
        final a = next();
        final b = next();
        expect(
          hammingDistance(a, b),
          _referenceHamming(a, b),
          reason: 'random pair $i: a=$a b=$b',
        );
      }
    });
  });

  group('perceptualFingerprint', () {
    test('combines size and modified millis', () {
      final fingerprint = perceptualFingerprint(
        size: 2048,
        lastModified: DateTime.fromMillisecondsSinceEpoch(5000),
      );
      expect(fingerprint, '2048_5000');
    });

    test('changes when size or mtime changes', () {
      final base = perceptualFingerprint(
        size: 10,
        lastModified: DateTime.fromMillisecondsSinceEpoch(1),
      );
      final biggerFile = perceptualFingerprint(
        size: 11,
        lastModified: DateTime.fromMillisecondsSinceEpoch(1),
      );
      final touched = perceptualFingerprint(
        size: 10,
        lastModified: DateTime.fromMillisecondsSinceEpoch(2),
      );
      expect(base, isNot(biggerFile));
      expect(base, isNot(touched));
    });

    test('versions video miniatures without invalidating image hashes', () {
      final modified = DateTime.fromMillisecondsSinceEpoch(5000);
      final image = visualPerceptualFingerprint(
        mediaType: MediaType.image,
        size: 2048,
        lastModified: modified,
      );
      final video = visualPerceptualFingerprint(
        mediaType: MediaType.video,
        size: 2048,
        lastModified: modified,
      );

      expect(image, '2048_5000');
      expect(video, 'video_thumbnail_v1_2048_5000');
    });
  });
}
