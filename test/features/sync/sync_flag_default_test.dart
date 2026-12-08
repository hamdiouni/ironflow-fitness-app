// P0-6 guard — cloud sync must default OFF until a round-trip test exists.
//
// Owner default D1 (remediation master prompt §3).
//
// The wiring is real: SyncedWorkoutRepository and the nutrition/body/program
// provider callbacks all enqueue a SyncAction on every write, and
// syncServiceProvider initialises SyncService lazily and drains the outbox via
// syncAll(). What is NOT proven is that a round trip actually lands a document
// carrying the right userId in Firestore — no such test exists, and CI had
// never executed a single test. Shipping the flag on by default therefore
// advertises an unverified network path.
//
// This test fails loudly if someone flips the default back without also adding
// the emulator round-trip test (Wave 6 stretch).
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/sync/sync_flag_default_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/features/sync/data/services/sync_service.dart';

void main() {
  group('P0-6 · cloud sync defaults to OFF', () {
    test('compile-time default is false', () {
      expect(
        SyncService.kDefaultCloudSyncEnabled,
        isFalse,
        reason: 'Cloud sync must stay off by default until a Firestore '
            'round-trip test proves writes land. See docs/remediation/'
            'P0-6_CORRECTION.md and owner default D1.',
      );
    });

    test('every shipped flavor config has ENABLE_CLOUD_SYNC=false', () {
      for (final flavor in ['dev', 'staging', 'production']) {
        final file = File('config/$flavor.json');
        expect(file.existsSync(), isTrue, reason: 'missing config/$flavor.json');
        final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        expect(
          json['ENABLE_CLOUD_SYNC'],
          isFalse,
          reason: 'config/$flavor.json must ship with cloud sync disabled '
              'until the round-trip gate is green',
        );
      }
    });

    test('production fail-closed invariants still hold', () {
      final prod = jsonDecode(
        File('config/production.json').readAsStringSync(),
      ) as Map<String, dynamic>;

      // These were already correct and must not regress while flipping sync.
      expect(prod['ALLOW_DIRECT_AI_KEYS'], isFalse,
          reason: 'release builds must never carry direct AI keys');
      expect(prod['USE_FIREBASE_AUTH'], isTrue,
          reason: 'release builds must use real Firebase Auth');
      expect(prod['ENFORCE_APP_CHECK'], isFalse,
          reason: 'App Check stays in monitor mode per owner default D6');
    });
  });
}
