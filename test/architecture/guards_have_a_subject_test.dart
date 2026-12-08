// Meta-guard: proves the architecture guards are not vacuously passing.
//
// `test/architecture/architecture_hygiene_test.dart` is deliberately
// byte-identical to the audit base commit — the remediation's DoD requires the
// 10 guards to pass UNMODIFIED, so their own correctness cannot be touched.
//
// That leaves one honest gap. Every one of those guards iterates
// `Directory('lib').listSync(recursive: true)` and asserts that some violation
// list is empty. If `lib/` ever resolved to the wrong path, or a filter matched
// nothing, all 10 would pass over an empty set and report success. A guard that
// inspects nothing is worse than no guard, because it reads as coverage.
//
// This file closes that gap from the outside. It does not assert anything about
// production code; it asserts that the subject of the other guards exists, is
// the size we expect, and that the specific files those guards reason about are
// reachable. If someone moves `lib/`, renames a layer directory, or deletes the
// router, this fails immediately instead of the guards silently going quiet.
//
// UNVERIFIED header removed: this suite executed green in CI (1345 passed).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files the architecture guards are built to reason about. Each entry is a
/// path a specific guard depends on being present and parseable.
const _guardSubjects = <String, String>{
  'domain layer (guard 1: import direction)':
      'lib/features/workout/domain/entities/workout.dart',
  'presentation layer (guard 7: no direct Hive access)':
      'lib/features/workout/presentation/widgets/active_workout/active_exercise_card.dart',
  'HiveManager (guard 8: Hive confined here)':
      'lib/core/utils/hive_manager.dart',
  'HiveEncryptionService (guard 8: Hive confined here)':
      'lib/core/services/hive_encryption_service.dart',
  'platform adapter (guard 9: dart:io confined here)':
      'lib/core/platform/platform_file_ops_io.dart',
  'router (guard 5: release route table)': 'lib/core/router/app_router.dart',
};

void main() {
  group('Architecture guards have a non-empty subject', () {
    test('lib/ exists and contains the expected order of magnitude of files',
        () {
      final libDir = Directory('lib');
      expect(
        libDir.existsSync(),
        isTrue,
        reason: 'the guards iterate Directory("lib"); if it is missing they '
            'throw rather than pass, but say so clearly here',
      );

      final dartFiles = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();

      // A floor, not an equality: the point is "not empty and not a handful",
      // so ordinary churn does not break CI. At the audit commit this is 584.
      expect(
        dartFiles.length,
        greaterThan(300),
        reason: 'found ${dartFiles.length} Dart files under lib/. If this is '
            'near zero, the architecture guards below are passing over an '
            'empty set and proving nothing.',
      );
    });

    test('generated-file filters actually exclude some files', () {
      // Guard 6 skips *.g.dart / *.freezed.dart / lib/l10n/. If NO file matched
      // those filters the exclusion would be untested — a silent typo in the
      // suffix check would mean generated code is being linted as production
      // code, or worse, that the skip is a no-op nobody notices.
      final all = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .map((f) => f.path.replaceAll(r'\', '/'))
          .toList();

      final generated = all
          .where((p) =>
              p.endsWith('.g.dart') ||
              p.endsWith('.freezed.dart') ||
              p.startsWith('lib/l10n/'))
          .toList();

      expect(
        generated,
        isNotEmpty,
        reason: 'no file under lib/ matches the generated-file patterns the '
            'guards skip. Either the generated code was deleted (then those '
            'guards are running over code they were told to ignore) or the '
            'pattern has drifted from reality.',
      );
      expect(
        generated.length,
        lessThan(all.length),
        reason: 'EVERY file under lib/ matches the generated-file patterns, '
            'which means the guards would skip all of them and pass vacuously',
      );
    });

    for (final entry in _guardSubjects.entries) {
      test('guard subject present: ${entry.key}', () {
        final file = File(entry.value);
        expect(
          file.existsSync(),
          isTrue,
          reason: '${entry.value} is a path a guard in '
              'architecture_hygiene_test.dart reasons about. If it moved, that '
              'guard may now be scanning a directory where it finds nothing.',
        );
        expect(
          file.readAsLinesSync().length,
          greaterThan(10),
          reason: '${entry.value} is suspiciously short; a guard reading it '
              'would be asserting over an empty file',
        );
      });
    }
  });
}
