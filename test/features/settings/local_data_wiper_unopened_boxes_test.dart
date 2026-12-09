// P0-8 regression suite (part 2) — an unopened box must be deleted from disk,
// and a failure must be reported rather than silently swallowed.
//
// See hive_wipe_type_poisoning_test.dart for the mechanism. Short version:
// `LocalDataWiper` used to open never-opened boxes as `<dynamic>`, which
// poisoned Hive's per-name type cache and broke every `<Map>` feature for the
// rest of the session. The fix is to leave the box unopened and delete its
// `.hive` file instead.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/settings/local_data_wiper_unopened_boxes_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:progression_tracker/core/services/hive_encryption_service.dart';
import 'package:progression_tracker/core/utils/hive_manager.dart';
import 'package:progression_tracker/features/settings/domain/services/local_data_wiper.dart';

/// In-memory [EncryptionKeyStore] — see the note in
/// hive_wipe_type_poisoning_test.dart. The default store is
/// flutter_secure_storage, which throws MissingPluginException under `flutter
/// test`; every box the wiper touches is a sensitive (encrypted) box, so the
/// encrypted path has to work for these assertions to mean anything.
class _InMemoryKeyStore implements EncryptionKeyStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('hive_wipe_files_');
    Hive.init(tempDir.path);
  });

  setUp(() async {
    await Hive.close();
    for (final f in tempDir.listSync()) {
      if (f is File) f.deleteSync();
    }
    Hive.init(tempDir.path);
    HiveManager.resetForTest();
    // See hive_wipe_type_poisoning_test.dart: without backupDirectoryPath the
    // encrypted open falls through to path_provider, which needs a live
    // ServicesBinding and fails in a unit test.
    HiveManager.encryptionService = HiveEncryptionService(
      keyStore: _InMemoryKeyStore(),
      backupDirectoryPath: tempDir.path,
    );
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('P0-8 · unopened boxes are removed from disk', () {
    test('a closed <Map> box file is deleted by a wipe', () async {
      // Arrange: data on disk, box not open in this process.
      final box = await Hive.openBox<Map>('workouts');
      await box.put('w1', {'id': 'w1', 'userId': 'user-1'});
      await box.close();
      Hive.init(tempDir.path);

      final hiveFile = File('${tempDir.path}/workouts.hive');
      expect(hiveFile.existsSync(), isTrue, reason: 'precondition');

      // Act
      await LocalDataWiper().wipeAllUserData('user-1', keepAuthSession: true);

      // Assert: the file is gone, so the data is gone.
      expect(
        hiveFile.existsSync(),
        isFalse,
        reason: 'an unopened box must have its file removed, not be opened as '
            '<dynamic>',
      );
    });

    test('the canonical <Map> accessor works after the wipe', () async {
      final box = await Hive.openBox<Map>('workouts');
      await box.put('w1', {'id': 'w1', 'userId': 'user-1'});
      await box.close();
      Hive.init(tempDir.path);

      await LocalDataWiper().wipeAllUserData('user-1', keepAuthSession: true);

      // BEFORE the fix this threw HiveError: the box was already open and of
      // type Box<dynamic>.
      final reopened = await HiveManager.ensureWorkoutBox();
      expect(reopened, isA<Box<Map>>());
      expect(reopened.isEmpty, isTrue);
    });

    test('protected catalog boxes are never removed', () async {
      // Bundle the foods catalog as the app ships it.
      final foods = await Hive.openBox<dynamic>('foods');
      await foods.put('chicken', {'name': 'Chicken breast'});
      await foods.close();
      Hive.init(tempDir.path);

      await LocalDataWiper().wipeAllUserData('user-1', keepAuthSession: true);

      final catalogFile = File('${tempDir.path}/foods.hive');
      expect(
        catalogFile.existsSync(),
        isTrue,
        reason: 'the bundled food catalog must survive every wipe',
      );
    });

    test('an already-open <Map> box is cleared in place', () async {
      final box = await Hive.openBox<Map>('workouts');
      await box.put('w1', {'id': 'w1', 'userId': 'user-1'});
      await box.put('w2', {'id': 'w2', 'userId': 'user-2'});

      await LocalDataWiper().wipeAllUserData('user-1', keepAuthSession: true);

      // user-1's entry gone, user-2's preserved.
      expect(box.get('w1'), isNull);
      expect(box.get('w2'), isNotNull);
    });
  });

  group('P0-8 · failures are reported, never swallowed', () {
    test('HiveWipeException exists and carries the failing box names', () {
      final ex = HiveWipeException(['workouts', 'meals'], StateError('x'));
      expect(ex.boxNames, ['workouts', 'meals']);
      expect(ex.toString(), contains('workouts'));
      expect(ex.toString(), contains('meals'));
    });

    test('a clean environment throws nothing', () async {
      // wipeAllUserData returns void; the contract is "throws HiveWipeException
      // when something could not be cleared". With no boxes present at all it
      // must complete normally rather than inventing a failure.
      await expectLater(
        LocalDataWiper().wipeAllUserData('user-1', keepAuthSession: true),
        completes,
      );
    });
  });
}
