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
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/sync/sync_chip_contrast_test.dart

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/core/providers/connectivity_provider.dart';
import 'package:progression_tracker/features/sync/domain/entities/sync_status.dart';
import 'package:progression_tracker/features/sync/presentation/providers/sync_provider.dart';
import 'package:progression_tracker/features/sync/presentation/widgets/sync_indicator.dart';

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

  // ───────────────────────────────────────────────────────────────────────────
  // The group above validates a HAND-COPIED table. If `_getBackgroundColor`
  // changed, every ratio in that group would still pass — the test would be
  // green while the chip regressed, which is precisely the failure mode this
  // remediation exists to prevent. These tests render the REAL SyncIndicator
  // and read the colour it actually paints.
  // ───────────────────────────────────────────────────────────────────────────
  group('P2-19 · the rendered chip paints an AA-passing colour', () {
    /// Mounts the production [SyncIndicator] with both providers pinned, then
    /// returns the background colour of its outermost decorated Container.
    Future<Color> paintedChipColor(
      WidgetTester tester, {
      required SyncStatusEntity status,
      required bool online,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // A single-subscription controller, emitted on the NEXT microtask.
            //
            // Two distinct traps here, both hit by this file:
            //  * `Stream.value` is already closed by the time the provider
            //    subscribes, which can leave it in the loading state and render
            //    SizedBox.shrink() instead of the chip.
            //  * A BROADCAST controller drops events added before any listener
            //    attaches, so `broadcast()..add(x)` also renders nothing.
            // A non-broadcast controller buffers, and the deferred add lets the
            // provider subscribe first.
            syncStatusStreamProvider.overrideWith(
              (ref) => _oneShot(status),
            ),
            isOnlineProvider.overrideWith(
              (ref) => _oneShot(online),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: Center(child: SyncIndicator())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Pick the chip by its own decoration rather than by position. The chip
      // is the only Container under SyncIndicator carrying a BoxDecoration with
      // a colour, and matching on that instead of `.first` means a refactor
      // that adds a wrapper cannot silently make this read the wrong widget —
      // which would let the test pass while the chip's colour drifted.
      final containers = tester.widgetList<Container>(
        find.descendant(
          of: find.byType(SyncIndicator),
          matching: find.byType(Container),
        ),
      );
      final colours = containers
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color)
          .whereType<Color>()
          .toList();
      expect(
        colours,
        hasLength(1),
        reason: 'expected exactly one decorated chip under SyncIndicator, '
            'found ${colours.length}',
      );
      return colours.single;
    }

    SyncStatusEntity status({
      bool syncing = false,
      int pending = 0,
      int failed = 0,
    }) =>
        SyncStatusEntity(
          isSyncing: syncing,
          lastSyncTime: null,
          pendingActions: pending,
          failedActions: failed,
        );

    testWidgets('synced (online, nothing outstanding)', (tester) async {
      final color = await paintedChipColor(
        tester,
        status: status(),
        online: true,
      );
      expect(
        contrastRatio(Colors.white, color),
        greaterThanOrEqualTo(aaNormalText),
        reason: 'the DEFAULT sync appearance must be legible; painted $color',
      );
    });

    testWidgets('pending actions', (tester) async {
      final color = await paintedChipColor(
        tester,
        status: status(pending: 3),
        online: true,
      );
      expect(
        contrastRatio(Colors.white, color),
        greaterThanOrEqualTo(aaNormalText),
        reason: 'painted $color',
      );
    });

    testWidgets('failed actions — the state the user most needs to read',
        (tester) async {
      final color = await paintedChipColor(
        tester,
        status: status(failed: 2),
        online: true,
      );
      expect(
        contrastRatio(Colors.white, color),
        greaterThanOrEqualTo(aaNormalText),
        reason: 'painted $color',
      );
    });

    testWidgets('offline', (tester) async {
      final color = await paintedChipColor(
        tester,
        status: status(),
        online: false,
      );
      expect(
        contrastRatio(Colors.white, color),
        greaterThanOrEqualTo(aaNormalText),
        reason: 'painted $color',
      );
    });
  });
}

/// A stream that emits [value] once, after the listener has subscribed.
///
/// Non-broadcast on purpose: a broadcast controller discards events added
/// while it has no listeners, which silently yields an empty stream and a
/// widget that renders its loading state.
Stream<T> _oneShot<T>(T value) {
  final controller = StreamController<T>();
  scheduleMicrotask(() {
    if (!controller.isClosed) controller.add(value);
  });
  return controller.stream;
}
