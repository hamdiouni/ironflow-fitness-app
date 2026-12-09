import 'dart:async';

import 'package:hive/hive.dart';
import 'package:progression_tracker/core/utils/app_logger.dart';
import 'package:progression_tracker/core/utils/hive_manager.dart';
import '../../domain/entities/user.dart';

/// Local session storage using Hive
/// Stores user session data for persistence across app restarts
///
/// ## P0-3 (remediation): atomicity
///
/// The original implementation wrote seven keys with seven independent
/// `await _box.put(...)` calls and cleared the whole box on sign-out. That had
/// four concrete failure modes:
///
/// 1. **Torn save.** A `clearSession()` interleaving with an in-flight
///    `saveSession()` (session refresh, resume-from-background) could land
///    `is_logged_in = true` while `user_id` still belonged to the *previous*
///    account, or vice versa. On the next cold boot `loadSession()` accepted
///    whatever mixture landed.
/// 2. **Mid-write exception.** `user.id.substring(0, 8)` in the debug log threw
///    `RangeError` for an id shorter than 8 characters, *after* two keys had
///    already been committed — producing exactly the partial state above.
/// 3. **Loud clear.** `clearSession()` called `_box.clear()`, which wipes every
///    key in the box, not just the session keys. `HiveDietPlanDataSource`
///    reads `user_id`/`is_logged_in` from this box.
/// 4. **No serialisation.** Seven `await`s are seven event-loop turns during
///    which another task may run.
///
/// The fix keeps the stored shape byte-identical (no migration needed) and adds
/// three things:
///
/// * a **static** serial queue, so every instance shares one lock. This matters:
///   `AuthSessionStorage()` is constructed fresh at each call site, so a
///   per-instance lock would have been decorative.
/// * **ordering discipline.** Save writes data first and the `is_logged_in`
///   marker last; clear deletes the marker first and the rest after. A crash or
///   exception at any point therefore leaves the box in a state that
///   `loadSession()` correctly reads as "not logged in", never as a half-user.
/// * **scoped clear.** Only the seven keys this class owns are removed.
class AuthSessionStorage {
  static const String _userIdKey = 'user_id';
  static const String _emailKey = 'email';
  static const String _displayNameKey = 'display_name';
  static const String _photoUrlKey = 'photo_url';
  static const String _createdAtKey = 'created_at';
  static const String _updatedAtKey = 'updated_at';
  static const String _isLoggedInKey = 'is_logged_in';

  /// Every session key this class owns. Used by [clearSession] so it never
  /// touches a co-tenant key, and by tests to assert completeness.
  static const List<String> ownedKeys = [
    _userIdKey,
    _emailKey,
    _displayNameKey,
    _photoUrlKey,
    _createdAtKey,
    _updatedAtKey,
    _isLoggedInKey,
  ];

  /// Serialises all mutations across **all** instances.
  ///
  /// Deliberately static: `AuthSessionStorage()` is constructed at each call
  /// site (`auth_repository_impl` ×3, `auth_notifier` ×2, `mock_auth_datasource`,
  /// `main.dart`), so an instance field mutex would protect nothing.
  static Future<void> _tail = Future<void>.value();

  /// True while an action body is running. A nested call would queue behind
  /// itself and deadlock, so it is asserted against rather than silently hung.
  static bool _insideAction = false;

  /// Runs [action] after every previously queued mutation has finished.
  ///
  /// The returned future completes with [action]'s result. Errors propagate to
  /// the caller but never break the chain for later callers — [_tail] is always
  /// completed with a value, never an error.
  ///
  /// Do not call this from inside a queued action; use the plain helpers.
  static Future<T> _serialised<T>(Future<T> Function() action) {
    final previous = _tail;
    final completer = Completer<void>();
    _tail = completer.future;
    return previous.then((_) async {
      assert(
        !_insideAction,
        'AuthSessionStorage: nested _serialised() call would deadlock',
      );
      _insideAction = true;
      try {
        return await action();
      } finally {
        _insideAction = false;
      }
    }).whenComplete(completer.complete);
  }

  Box<dynamic> get _box => HiveManager.getAuthSessionBox();

  /// Renders an id safe for a log line without ever throwing and without
  /// emitting a full identifier.
  static String _redactId(String id) {
    if (id.length <= 8) return '${id.substring(0, id.length.clamp(0, 3))}…';
    return '${id.substring(0, 8)}…';
  }

  /// Save user session.
  ///
  /// Writes the identity payload first and flips [is_logged_in] last, so a
  /// failure part-way through can never be mistaken for a complete session.
  Future<void> saveSession(User user) {
    return _serialised(() async {
      AppLogger.debug('📊 [AuthSession] Saving user session...');
      AppLogger.debug('🔍 [AuthSession] User ID: ${_redactId(user.id)}');

      // If an earlier session is still marked live, drop the marker before
      // rewriting the payload. Prevents a second account's data from being
      // visible alongside the previous account's marker mid-write.
      await _box.put(_isLoggedInKey, false);

      await _box.put(_userIdKey, user.id);
      await _box.put(_emailKey, user.email);
      await _box.put(_displayNameKey, user.displayName);
      await _box.put(_photoUrlKey, user.photoUrl);
      await _box.put(_createdAtKey, user.createdAt.toIso8601String());
      await _box.put(_updatedAtKey, user.updatedAt.toIso8601String());

      // Commit point. Everything above is inert until this key flips.
      await _box.put(_isLoggedInKey, true);

      AppLogger.debug('✅ [AuthSession] Session saved successfully');
    });
  }

  /// Load user session
  Future<User?> loadSession() async {
    AppLogger.debug('📊 [AuthSession] Loading user session...');

    final isLoggedIn = _box.get(_isLoggedInKey, defaultValue: false) as bool;

    if (!isLoggedIn) {
      AppLogger.debug('⚠️ [AuthSession] No active session found');
      return null;
    }

    final userId = _box.get(_userIdKey) as String?;
    final email = _box.get(_emailKey) as String?;

    if (userId == null || email == null) {
      AppLogger.debug('⚠️ [AuthSession] Incomplete session data');
      return null;
    }

    final displayName = _box.get(_displayNameKey) as String?;
    final photoUrl = _box.get(_photoUrlKey) as String?;
    final createdAtStr = _box.get(_createdAtKey) as String?;
    final updatedAtStr = _box.get(_updatedAtKey) as String?;

    final user = User(
      id: userId,
      email: email,
      displayName: displayName,
      photoUrl: photoUrl,
      createdAt: createdAtStr != null
          ? DateTime.parse(createdAtStr)
          : DateTime.now(),
      updatedAt: updatedAtStr != null
          ? DateTime.parse(updatedAtStr)
          : DateTime.now(),
    );

    AppLogger.debug('✅ [AuthSession] Session loaded successfully');
    AppLogger.debug('🔍 [AuthSession] User ID: ${_redactId(userId)}');

    return user;
  }

  /// Clear user session.
  ///
  /// Deletes the sign-in marker **first**, so an interrupted clear is read as
  /// "logged out" rather than "logged in as a partially erased user". Only the
  /// keys this class owns are removed — previously this was `_box.clear()`,
  /// which also wiped anything else stored in the shared `auth_session` box.
  Future<void> clearSession() {
    return _serialised(() async {
      AppLogger.debug('📊 [AuthSession] Clearing user session...');

      await _box.delete(_isLoggedInKey);

      for (final key in ownedKeys) {
        if (key == _isLoggedInKey) continue;
        await _box.delete(key);
      }

      AppLogger.debug('✅ [AuthSession] Session cleared successfully');
    });
  }

  /// Check if user is logged in
  Future<bool> isLoggedIn() async {
    final isLoggedIn = _box.get(_isLoggedInKey, defaultValue: false) as bool;
    AppLogger.debug('📊 [AuthSession] Checking login status: $isLoggedIn');
    return isLoggedIn;
  }

  /// Get stored user ID
  String? getUserId() {
    return _box.get(_userIdKey) as String?;
  }
}
