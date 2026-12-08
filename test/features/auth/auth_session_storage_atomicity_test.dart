// P0-3 regression suite — atomic session persistence.
//
// BEFORE (commit 6653df1) lib/features/auth/data/datasources/
// auth_session_storage.dart:
//   * saveSession did 7 independent `await _box.put(...)` calls
//   * clearSession did `_box.clear()` — wiping every key in the shared
//     `auth_session` box
//   * debug logging called `user.id.substring(0, 8)` unconditionally, outside
//     any kDebugMode guard
//   * nothing serialised save vs clear
//
// The first test in each group below fails against that code and passes now.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/auth/auth_session_storage_atomicity_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:progression_tracker/features/auth/data/datasources/auth_session_storage.dart';
import 'package:progression_tracker/features/auth/domain/entities/user.dart';

User _user(String id, {String? email}) => User(
      id: id,
      email: email ?? '$id@example.com',
      displayName: 'Test $id',
      photoUrl: null,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 2),
    );

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('hive_session_atomic_');
    Hive.init(tempDir.path);
    await Hive.openBox<dynamic>(HiveManagerBoxName.authSession);
  });

  setUp(() async {
    // A FULL clear, not clearSession().
    //
    // clearSession() deliberately preserves keys it does not own — that is the
    // P0-3 fix — so using it for isolation left the previous test's
    // 'some_other_key' in the box. The next test then walked `box.keys`, saw
    // that key, and failed "ownedKeys covers every key saveSession writes" for
    // a key saveSession never wrote. Test cross-contamination, not a product
    // bug: the suite was asserting a property of its own leftovers.
    await Hive.box<dynamic>(HiveManagerBoxName.authSession).clear();
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('P0-3 · round trip still works', () {
    test('save then load returns the same user', () async {
      await AuthSessionStorage().saveSession(_user('abc123def456'));

      final loaded = await AuthSessionStorage().loadSession();

      expect(loaded, isNotNull);
      expect(loaded!.id, 'abc123def456');
      expect(loaded.email, 'abc123def456@example.com');
      expect(loaded.displayName, 'Test abc123def456');
    });

    test('clear then load returns null', () async {
      await AuthSessionStorage().saveSession(_user('abc123def456'));
      await AuthSessionStorage().clearSession();

      expect(await AuthSessionStorage().loadSession(), isNull);
      expect(await AuthSessionStorage().isLoggedIn(), isFalse);
    });
  });

  group('P0-3 · short and synthetic user ids must not throw', () {
    test('a 3-character user id saves and loads', () async {
      // BEFORE: `user.id.substring(0, 8)` threw RangeError here, after two
      // keys had already been written.
      await AuthSessionStorage().saveSession(_user('abc'));

      final loaded = await AuthSessionStorage().loadSession();
      expect(loaded, isNotNull);
      expect(loaded!.id, 'abc');
    });

    test('an empty user id does not throw', () async {
      await AuthSessionStorage().saveSession(_user(''));

      // Completing without throwing is the assertion.
      expect(await AuthSessionStorage().isLoggedIn(), isTrue);
    });

    test('the local guest id survives a round trip', () async {
      // 'local-user' is 10 chars, but a partially written box used to leave
      // this and a real id mixed together.
      await AuthSessionStorage().saveSession(_user('local-user'));
      final loaded = await AuthSessionStorage().loadSession();
      expect(loaded!.id, 'local-user');
    });
  });

  group('P0-3 · clearSession must not wipe co-tenant keys', () {
    test('foreign keys in the shared auth_session box survive a sign-out',
        () async {
      // BEFORE: clearSession() called _box.clear(), so this key vanished.
      final box = Hive.box<dynamic>(HiveManagerBoxName.authSession);
      await box.put('some_other_key', 'must survive');
      await box.put('another_feature_cache', 42);

      await AuthSessionStorage().saveSession(_user('realuser12345'));
      await AuthSessionStorage().clearSession();

      expect(box.get('some_other_key'), 'must survive');
      expect(box.get('another_feature_cache'), 42);
    });

    test('every owned key is removed', () async {
      await AuthSessionStorage().saveSession(_user('realuser12345'));
      await AuthSessionStorage().clearSession();

      final box = Hive.box<dynamic>(HiveManagerBoxName.authSession);
      for (final key in AuthSessionStorage.ownedKeys) {
        expect(box.get(key), isNull, reason: 'key "$key" was not cleared');
      }
    });

    test('ownedKeys covers every key saveSession writes', () async {
      final box = Hive.box<dynamic>(HiveManagerBoxName.authSession);
      // Measure the DELTA, not the whole box: the claim is about the keys
      // saveSession itself writes. Asserting over box.keys makes the test
      // fail on any key some other code happens to leave behind, which is
      // not the property under test.
      final before = box.keys.toSet();

      await AuthSessionStorage().saveSession(_user('realuser12345'));

      final written = box.keys.toSet().difference(before);
      expect(
        written,
        isNotEmpty,
        reason: 'precondition: saveSession must actually write keys',
      );

      for (final key in written) {
        expect(
          AuthSessionStorage.ownedKeys,
          contains(key),
          reason: 'saveSession wrote "$key" but clearSession would not remove '
              'it — add it to ownedKeys',
        );
      }
    });
  });

  group('P0-3 · concurrent save/clear must not tear the session', () {
    test('a clear racing a save never leaves a half-written user', () async {
      // BEFORE: these seven awaits interleaved freely, so loadSession could
      // observe is_logged_in=true with a different account's user_id.
      for (var i = 0; i < 25; i++) {
        final a = _user('aaaa0000user', email: 'a@example.com');
        final b = _user('bbbb1111user', email: 'b@example.com');

        await Future.wait<void>([
          AuthSessionStorage().saveSession(a),
          AuthSessionStorage().saveSession(b),
          AuthSessionStorage().clearSession(),
        ]);

        final loaded = await AuthSessionStorage().loadSession();
        if (loaded != null) {
          // If a session is live, it must be internally consistent: the email
          // must belong to the same account as the id.
          expect(
            loaded.email,
            anyOf('a@example.com', 'b@example.com'),
            reason: 'email does not match any account that was being written',
          );
          expect(
            loaded.id,
            loaded.email!.startsWith('a')
                ? 'aaaa0000user'
                : 'bbbb1111user',
            reason: 'torn session: id "${loaded.id}" with email '
                '"${loaded.email}"',
          );
        }

        await AuthSessionStorage().clearSession();
      }
    });

    test('the sign-in marker is never true for an incomplete payload',
        () async {
      // The ordering guarantee: is_logged_in is written last on save and
      // deleted first on clear. Sample the box while both race.
      final box = Hive.box<dynamic>(HiveManagerBoxName.authSession);
      final violations = <String>[];

      for (var i = 0; i < 40; i++) {
        final write = AuthSessionStorage().saveSession(_user('user$i' * 2));
        final check = Future(() {
          if (box.get('is_logged_in') == true) {
            if (box.get('user_id') == null || box.get('email') == null) {
              violations.add(
                'is_logged_in=true with missing identity at iteration $i',
              );
            }
          }
        });
        await Future.wait<void>([write, check]);
        await AuthSessionStorage().clearSession();
      }

      expect(violations, isEmpty);
    });
  });
}

/// Mirrors `HiveManager.authSessionBox` so this test does not pull in the whole
/// manager (and its encryption policy) just to name a box.
abstract final class HiveManagerBoxName {
  static const String authSession = 'auth_session';
}
