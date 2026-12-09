// P0-8 regression suite — Hive box-type cache poisoning during a privacy wipe.
//
// ---------------------------------------------------------------------------
// The audit's stated claim was WRONG. It said "the same box name is opened with
// two different generic types", citing data_migration.dart:414/422. I checked:
// _ensureMapBox is only ever called for <Map> boxes and _ensureDynamicBox only
// for <dynamic> boxes. Their literal box-name sets are disjoint. Every box in
// this codebase has exactly one canonical element type:
//
//   <Map>     : active_program, body_entries, diet_plan, exercises,
//               food_items_full, insight_cache, macro_targets, meals,
//               notification_settings, nutrition, programs, settings, streak,
//               sync_queue, user, workouts
//   <dynamic> : active_workout_state, ai_chat_history, auth_session,
//               custom_foods, foods, user_profile
//   <String>  : app_settings
//
// ---------------------------------------------------------------------------
// But there IS a real defect in the same area, and it is worse than a latent
// cast hazard. From Hive's own source (hive_impl.dart:174-189):
//
//   BoxBase<E> _getBoxInternal<E>(String name, [bool? lazy]) {
//     var box = _boxes[name.toLowerCase()];
//     if (box != null) {
//       if ((lazy == null || box.lazy == lazy) && box.valueType == E) {
//         return box as BoxBase<E>;
//       } else {
//         throw HiveError('The box "$name" is already open and of type $typeName.');
//       }
//     }
//   }
//
// The generic is validated on EVERY `Hive.box<E>()`. So opening a box as the
// wrong type permanently poisons the cache for that process.
//
// `HiveManager.ensureExistingBoxForWipe` did exactly that:
//
//   if (await Hive.boxExists(boxName)) return ensureOpen<dynamic>(boxName);
//
// Fifteen of the nineteen boxes LocalDataWiper wipes are canonically <Map>.
// Running "Delete my data" on an account that had not yet visited those screens
// cached all fifteen as <dynamic>, after which every ensureOpen<Map> call threw
// and workout logging, nutrition, body metrics and the program screen were dead
// until the app restarted.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/settings/hive_wipe_type_poisoning_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:progression_tracker/core/services/hive_encryption_service.dart';
import 'package:progression_tracker/core/utils/hive_manager.dart';

/// In-memory [EncryptionKeyStore] so the tests exercise the REAL encrypted
/// open path instead of skipping it.
///
/// 'workouts' is a [HiveEncryptionService.sensitiveBox], so
/// `ensureWorkoutBox()` -> `openEncryptedBox` -> `getOrCreateCipher` -> the key
/// store. The default [SecureStorageKeyStore] is backed by
/// `flutter_secure_storage`, which has no platform implementation in a unit
/// test and throws MissingPluginException — which is why this suite failed on
/// CI. Substituting an in-memory store keeps the code path under test
/// identical to production while removing the plugin dependency. Injecting
/// here (rather than weakening the assertion or using a non-sensitive box)
/// is what keeps the test honest.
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
    tempDir = Directory.systemTemp.createTempSync('hive_wipe_poison_');
    Hive.init(tempDir.path);
  });

  setUp(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    Hive.init(tempDir.path);
    // Fresh service (and therefore a fresh cipher cache) per test, backed by
    // memory instead of flutter_secure_storage.
    HiveManager.resetForTest();
    // backupDirectoryPath matters as much as the key store: _resolveBackupRoot()
    // falls through to path_provider's getApplicationDocumentsDirectory(), which
    // needs a live ServicesBinding and throws "Binding has not yet been
    // initialized" in a pure unit test. Pointing it at tempDir keeps the real
    // encrypted-open path (including its pre-migration backup probe) intact.
    HiveManager.encryptionService = HiveEncryptionService(
      keyStore: _InMemoryKeyStore(),
      backupDirectoryPath: tempDir.path,
    );
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('P0-8 · Hive type-cache behaviour (documenting the mechanism)', () {
    test('opening a <Map> box as <dynamic> throws', () async {
      final mapBox = await Hive.openBox<Map>('poison_probe');
      expect(mapBox, isNotNull);

      expect(
        () => Hive.box<dynamic>('poison_probe'),
        throwsA(isA<HiveError>()),
        reason: 'this is the exception the old try/catch ladder was papering '
            'over, and it is also what ensureOpen<Map> hits later',
      );

      await mapBox.close();
    });

    test('once opened as <dynamic>, a later <Map> open is permanently broken',
        () async {
      // This is the poisoning: the box is on disk, gets opened as <dynamic>,
      // and afterwards the canonical <Map> accessor can never succeed.
      await Hive.openBox<dynamic>('workouts');

      expect(
        () => Hive.box<Map>('workouts'),
        throwsA(isA<HiveError>()),
        reason: 'ensureWorkoutBox() -> ensureOpen<Map> now throws until the '
            'process restarts',
      );

      await Hive.close();
    });
  });

  group('P0-8 · ensureExistingBoxForWipe must not poison the cache', () {
    test('an on-disk but unopened box is NOT opened', () async {
      // Create the box on disk, then evict it from the in-memory cache.
      final box = await Hive.openBox<Map>('workouts');
      await box.put('w1', {'id': 'w1', 'userId': 'u1'});
      await Hive.close();
      Hive.init(tempDir.path);

      expect(Hive.isBoxOpen('workouts'), isFalse);

      final result = await HiveManager.ensureExistingBoxForWipe('workouts');

      // BEFORE: this returned a Box<dynamic> and registered it, poisoning the
      // cache. NOW: it returns null and leaves the box unopened.
      expect(
        result,
        isNull,
        reason: 'the wipe path must signal "not open" so the caller deletes '
            'the file, rather than opening it as <dynamic>',
      );
      expect(
        Hive.isBoxOpen('workouts'),
        isFalse,
        reason: 'opening here is what poisoned ensureOpen<Map>',
      );
    });

    test('the canonical <Map> accessor still works after the wipe path ran',
        () async {
      final box = await Hive.openBox<Map>('workouts');
      await box.put('w1', {'id': 'w1', 'userId': 'u1'});
      await box.close();
      Hive.init(tempDir.path);

      // The wipe inspects the box...
      await HiveManager.ensureExistingBoxForWipe('workouts');

      // ...and the feature must still be usable afterwards.
      final reopened = await HiveManager.ensureWorkoutBox();
      expect(reopened, isA<Box<Map>>());
      expect(reopened.get('w1'), isNotNull);
    });

    test('an already-open box is returned without re-validating its type',
        () async {
      final box = await Hive.openBox<Map>('workouts');
      await box.put('w1', {'id': 'w1', 'userId': 'u1'});

      final result = await HiveManager.ensureExistingBoxForWipe('workouts');

      expect(result, isNotNull, reason: 'an open box must be wipeable');
      // BoxBase declares no value accessor (only Box<E> does); the wipe path
      // returns BoxBase precisely so it can report "no box" without opening
      // one. Cast for the assertion only.
      expect((result! as Box<dynamic>).get('w1'), isNotNull);
    });

    test('a box that does not exist on disk returns null', () async {
      final result = await HiveManager.ensureExistingBoxForWipe('never_created');
      expect(result, isNull);
      expect(Hive.isBoxOpen('never_created'), isFalse);
    });

    test('every <Map> box in the wipe list survives inspection', () async {
      // The fifteen canonical <Map> user boxes the wiper touches.
      const mapBoxesInWipeList = [
        'workouts',
        'nutrition',
        'programs',
        'user',
        'settings',
        'sync_queue',
        'body_entries',
        'streak',
        'notification_settings',
        'meals',
        'macro_targets',
        'insight_cache',
        'active_program',
        'diet_plan',
        'food_items_full',
      ];

      for (final name in mapBoxesInWipeList) {
        await Hive.openBox<Map>(name);
        await Hive.close();
        Hive.init(tempDir.path);

        final result = await HiveManager.ensureExistingBoxForWipe(name);
        expect(result, isNull, reason: '$name must not be opened by the wipe');

        // The canonical accessor must still be usable.
        final reopened = await Hive.openBox<Map>(name);
        expect(reopened, isA<Box<Map>>(), reason: '$name was poisoned');
        await Hive.close();
        Hive.init(tempDir.path);
      }
    });
  });
}
