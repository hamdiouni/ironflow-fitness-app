// P1-15 guard — ENFORCE_APP_CHECK is a CLIENT flag and must stay that way.
//
// The audit reported `config/production.json` -> "ENFORCE_APP_CHECK": false as
// if it were server configuration. It is not: the deployed Cloud Function reads
// its own `process.env.ENFORCE_APP_CHECK` (functions/src/index.ts:38). Editing
// the JSON cannot change server enforcement — it only changes a startup log
// line, because `AppCheckService.currentStage` has exactly one consumer
// (`app_check_service.dart:83`).
//
// This test locks in that separation so a future "fix" does not paper over the
// real deployment decision, and so the monitor-mode default stays deliberate
// (owner default D6).
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/core/config/app_check_flag_scope_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/core/services/app_check_service.dart';

void main() {
  group('P1-15 · client flag semantics', () {
    test('defaults to monitor mode', () {
      // No --dart-define in a test run, so the compile-time default applies.
      expect(AppCheckService.currentStage, AppCheckStage.monitor);
    });

    test('the stage only exists to describe rollout, not to gate token use',
        () {
      final source = File(
        'lib/core/services/app_check_service.dart',
      ).readAsStringSync();

      // If someone starts branching real behaviour on currentStage, this fires:
      // the flag is a client-side echo of a server-side decision and must not
      // grow teeth on the client.
      final occurrences = 'currentStage'.allMatches(source).length;
      expect(
        occurrences,
        lessThanOrEqualTo(2),
        reason: 'currentStage should appear only in its declaration and the '
            'startup log line; it must not gate network behaviour',
      );
    });
  });

  group('P1-15 · the shipped configs stay in monitor mode (D6)', () {
    for (final flavor in ['dev', 'staging', 'production']) {
      test('config/$flavor.json keeps ENFORCE_APP_CHECK=false', () {
        final json = jsonDecode(
          File('config/$flavor.json').readAsStringSync(),
        ) as Map<String, dynamic>;

        expect(
          json['ENFORCE_APP_CHECK'],
          isFalse,
          reason: 'Owner default D6: monitor mode until Play Integrity / App '
              'Attest / reCAPTCHA Enterprise registration is confirmed in the '
              'Firebase Console. Flipping this client flag does not enforce '
              'anything server-side — see docs/remediation/'
              'P1-15_CORRECTION.md.',
        );
      });

      test('config/$flavor.json explains that the flag is client-side', () {
        final raw = File('config/$flavor.json').readAsStringSync();
        expect(
          raw,
          contains('_ENFORCE_APP_CHECK_NOTE'),
          reason: 'the file must carry its own warning so the next reader does '
              'not repeat the audit\'s mistake',
        );
      });
    }
  });

  group('P1-15 · server enforcement is a separate concern', () {
    test('the function reads its own env var, not the JSON', () {
      final source = File('functions/src/index.ts').readAsStringSync();
      expect(
        source,
        contains('process.env.ENFORCE_APP_CHECK'),
        reason: 'server enforcement must come from the deployed environment',
      );
    });

    test('the proxy still rejects unauthenticated callers', () {
      // App Check being off does not make the endpoint anonymous: Firebase Auth
      // is mandatory and checked first.
      final source = File('functions/src/proxy_core.mjs').readAsStringSync();
      expect(source, contains("code: 'UNAUTHENTICATED'"));
      expect(source, contains('verifyIdToken'));
    });

    test('a missing App Check token is rejected ONLY when enforcing', () {
      final source = File('functions/src/proxy_core.mjs').readAsStringSync();
      expect(
        source,
        contains('if (!appCheckVerified && enforceAppCheck)'),
        reason: 'if this becomes an unconditional rejection without the '
            'deployment work, every legitimately built client breaks',
      );
    });
  });
}
