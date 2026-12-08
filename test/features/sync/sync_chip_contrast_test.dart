// P2-19 regression suite — the sync chip must carry white text at WCAG AA.
//
// BEFORE (6653df1) `_getBackgroundColor` returned the default Material swatches
// and the label is a hard `Colors.white` at fontSize 12. Measured contrast
// (relative luminance, sRGB):
//
//   Colors.grey   0xFF9E9E9E -> 2.68:1   FAIL
//   Colors.red    0xFFF44336 -> 3.68:1   FAIL for normal text
//   Colors.orange 0xFFFF9800 -> 2.16:1   FAIL  <- the "3 pending" state, worst
//   Colors.green  0xFF4CAF50 -> 2.78:1   FAIL  <- the normal "Synced" state
//
// So the app's *default* sync appearance ("Synced") was below AA, and the chip
// that reports a sync failure was barely legible in the state that matters most.
//
// This suite recomputes the ratios rather than trusting the comment. It is a
// pure-Dart test with no widget harness, because the defect is arithmetic, not
// rendering — no Flutter binding is needed to prove 2.78 < 4.5.
//
// UNVERIFIED: STATIC MODE — never executed. Run with:
//   flutter test test/features/sync/sync_chip_contrast_test.dart

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG 2.1 relative luminance.
double _relativeLuminance(Color c) {
  double channel(double v) {
    return v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4) as double;
  }

  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// WCAG 2.1 contrast ratio.
double contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// WCAG AA for normal-size text (below 18pt / 14pt bold).
const aaNormalText = 4.5;

void main() {
  const white = Colors.white;

  group('P2-19 · sync chip palette meets WCAG AA with white text', () {
    // The palette now shipped, mirroring _getBackgroundColor.
    final shipped = <String, Color>{
      'offline (grey[800])': Colors.grey[800]!,
      'failed (red[700])': Colors.red[700]!,
      'pending (deepOrange[900])': Colors.deepOrange[900]!,
      'synced (green[800])': Colors.green[800]!,
    };

    shipped.forEach((state, background) {
      test('$state passes AA', () {
        final ratio = contrastRatio(white, background);
        expect(
          ratio,
          greaterThanOrEqualTo(aaNormalText),
          reason: 'white 12px text on $state is ${ratio.toStringAsFixed(2)}:1, '
              'below the $aaNormalText:1 AA floor',
        );
      });
    });

    test('the OLD palette is provably below AA — this is the regression', () {
      // Pinning the old values keeps the test honest: if someone reverts the
      // fix, at least the reason is recorded and checkable.
      final old = <String, Color>{
        'Colors.grey': Colors.grey,
        'Colors.red': Colors.red,
        'Colors.orange': Colors.orange,
        'Colors.green': Colors.green,
      };

      final failing = old.entries
          .where((e) => contrastRatio(white, e.value) < aaNormalText)
          .map((e) => '${e.key} '
              '(${contrastRatio(white, e.value).toStringAsFixed(2)}:1)')
          .toList();

      expect(
        failing,
        hasLength(4),
        reason: 'all four original swatches failed AA; got $failing',
      );
    });
  });

  group('P2-19 · the ratio function itself is correct', () {
    test('white on black is the maximum 21:1', () {
      expect(contrastRatio(Colors.white, Colors.black), closeTo(21.0, 0.01));
    });

    test('identical colours are 1:1', () {
      expect(contrastRatio(Colors.white, Colors.white), closeTo(1.0, 0.001));
    });

    test('ratio is order-independent', () {
      expect(
        contrastRatio(Colors.white, Colors.green[800]!),
        closeTo(contrastRatio(Colors.green[800]!, Colors.white), 1e-9),
      );
    });

    test('a known midpoint: white on #767676 is ~4.54:1', () {
      // #767676 is the canonical lightest grey that passes AA with white.
      expect(
        contrastRatio(Colors.white, const Color(0xFF767676)),
        closeTo(4.54, 0.05),
      );
    });
  });
}
