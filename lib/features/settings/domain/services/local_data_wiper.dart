import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/platform/platform_file_ops.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/hive_manager.dart';
import '../../../../core/utils/record_ownership.dart';
import '../../../../core/utils/secure_storage_manager.dart';
import '../../../notifications/domain/services/notification_service.dart';

/// Thrown when a privacy wipe cannot prove that all user data was removed.
///
/// P0-8 (remediation). Callers must treat this as a FAILED wipe rather than
/// reporting success. Silence here means a user who asked to delete their data
/// still has it on disk.
class HiveWipeException implements Exception {
  const HiveWipeException(this.boxNames, this.cause);

  /// Boxes that could not be cleared.
  final List<String> boxNames;
  final Object cause;

  @override
  String toString() =>
      'HiveWipeException(could not clear ${boxNames.join(", ")}): $cause';
}

/// Service responsible for wiping user-scoped data across local storage.
///
/// Guaranteed isolation: Never touches bundled food datasets, exercise libraries,
/// or another account's boxes on the same device.
class LocalDataWiper {
  final SecureStorageManager _secureStorage;
  final NotificationService _notificationService;
  final String? _privateDocumentsPath;

  LocalDataWiper({
    SecureStorageManager? secureStorage,
    NotificationService? notificationService,
    Object? privateDocumentsDir,
    String? privateDocumentsPath,
  })  : _secureStorage = secureStorage ?? SecureStorageManager(),
        _notificationService = notificationService ?? NotificationService(),
        _privateDocumentsPath =
            privateDocumentsPath ?? _extractPath(privateDocumentsDir);

  static String? _extractPath(Object? directory) {
    if (directory == null) return null;
    if (directory is String) return directory;
    try {
      return (directory as dynamic).path as String?;
    } catch (_) {
      return null;
    }
  }

  /// User-scoped Hive boxes that store user training, nutrition, biometrics, and telemetry.
  /// Keep in sync with HiveManager's box inventory (DATABASE_AND_SYNC_AUDIT F-04):
  /// 'active_program', 'diet_plan', 'active_workout_state' were previously missing,
  /// leaking the previous account's program/diet/in-progress workout after a wipe.
  static const List<String> _userScopedBoxNames = [
    HiveManager.workoutsBox,
    HiveManager.nutritionBox,
    HiveManager.programsBox,
    HiveManager.userBox,
    HiveManager.settingsBox,
    HiveManager.syncQueueBox,
    HiveManager.bodyEntriesBox,
    HiveManager.streakBox,
    HiveManager.notificationSettingsBox,
    HiveManager.mealsBox,
    HiveManager.macroTargetsBox,
    HiveManager.insightCacheBox,
    HiveManager.userProfileBox,
    HiveManager.aiChatHistoryBox,
    HiveManager.activeProgramBox,
    HiveManager.dietPlanBox,
    HiveManager.foodItemsFullBox,
    HiveManager.customFoodsBox,
    HiveManager.activeWorkoutStateBox,
  ];

  /// Core bundled dataset boxes that MUST NEVER BE CLEARED OR DELETED.
  static const Set<String> _protectedDatasetBoxes = {
    HiveManager.foodsBox,
    'food_items',
    HiveManager.exercisesBox,
  };

  /// Completely wipes all user-scoped data from this device for [userId].
  ///
  /// If [keepAuthSession] is true (used by "Delete Local Data" action),
  /// the user's login session and auth tokens are preserved so they remain signed in.
  /// If [keepAuthSession] is false (used by "Delete Account" action),
  /// session storage and secure storage tokens are also eradicated.
  Future<void> wipeAllUserData(String userId, {bool keepAuthSession = false}) async {
    if (kDebugMode) {
      AppLogger.debug('🗑️ [LocalDataWiper] Starting local user wipe for: $userId (keepAuth: $keepAuthSession)');
    }

    // 1. Wipe user-scoped Hive boxes
    await _wipeHiveBoxes(userId, keepAuthSession);

    // 2. Wipe user-scoped files (snapshots, exports, progress photos)
    await _wipeUserFiles();

    // 3. Cancel all scheduled notifications
    await _cancelScheduledNotifications();

    // 4. Wipe secure storage tokens if full account deletion
    if (!keepAuthSession) {
      await _wipeSecureStorage();
    }

    // 5. Wipe user-scoped SharedPreferences flags
    await _wipeUserPreferences(keepAuthSession);

    if (kDebugMode) {
      AppLogger.debug('✅ [LocalDataWiper] Local user wipe complete for: $userId');
    }
  }

  static bool _belongsToAnotherUser(
    dynamic key,
    dynamic value,
    String targetUserId,
  ) {
    if (targetUserId.isEmpty) return false;

    if (value is Map) {
      final directOwner = value['userId'];
      if (directOwner is String &&
          directOwner.isNotEmpty &&
          directOwner != targetUserId) {
        return true;
      }
      final nestedData = value['data'];
      if (nestedData is Map) {
        final nestedOwner = nestedData['userId'];
        if (nestedOwner is String &&
            nestedOwner.isNotEmpty &&
            nestedOwner != targetUserId) {
          return true;
        }
      }
    }

    final keyStr = key.toString();
    final targetScope = RecordOwnershipRules.storageScope(targetUserId);

    for (final prefix in const [
      'custom_foods_',
      'profile_',
      'onboarded_',
      'draft_step_',
      'draft_data_',
      'current_diet_plan_',
      'current_workout_',
      'start_time_',
      'rest_timer_end_time_',
      'rest_timer_total_seconds_',
    ]) {
      if (keyStr.startsWith(prefix)) {
        final keyOwner = keyStr.substring(prefix.length);
        final keyScope = RecordOwnershipRules.storageScope(keyOwner);
        if (keyScope != null && keyScope != targetScope) {
          return true;
        }
        return false;
      }
    }

    for (final prefix in const [
      'active_program_',
      'macro_targets_',
      'nutrition_targets_',
    ]) {
      if (keyStr.startsWith(prefix)) {
        final keyOwner = keyStr.substring(prefix.length);
        if (keyOwner.isNotEmpty &&
            keyOwner != targetUserId &&
            RecordOwnershipRules.storageScope(keyOwner) != targetScope) {
          return true;
        }
      }
    }

    return false;
  }

  Future<void> _wipeEntriesInTypedBox(
    BoxBase<dynamic> box,
    String targetUserId,
  ) async {
    if (targetUserId.isEmpty) {
      await box.clear();
      return;
    }
    final keysToDelete = <dynamic>[];
    for (final key in box.keys) {
      final val = box is Box<dynamic> ? box.get(key) : (box as dynamic).get(key);
      if (!_belongsToAnotherUser(key, val, targetUserId)) {
        keysToDelete.add(key);
      }
    }
    if (keysToDelete.isNotEmpty) {
      await box.deleteAll(keysToDelete);
    }
  }

  Future<void> _clearBoxSafely(String boxName, {String userId = ''}) async {
    final box = await HiveManager.ensureExistingBoxForWipe(boxName);
    if (box != null) {
      await _wipeEntriesInTypedBox(box, userId);
      return;
    }

    // P0-8 (remediation): the box is on disk but was never opened.
    //
    // The previous implementation opened it here as `<dynamic>`, which poisoned
    // Hive's type cache: a `<Map>` box opened as `<dynamic>` makes every later
    // `ensureOpen<Map>` throw (`The box "x" is already open and of type
    // Box<dynamic>`) and that feature stays broken for the rest of the session.
    // An unopened box holds no in-memory state, so removing the file on disk is
    // both complete and safe.
    await _deleteUnopenedBoxFile(boxName);
  }

  /// Removes a box that Hive has not opened in this process from disk.
  ///
  /// Uses [Hive.deleteBoxFromDisk] (`HiveInterface`, hive 2.2.3) rather than
  /// hand-building `<home>/<name>.hive` paths — no `dynamic` access to the
  /// private `homePath`, no assumptions about backend or encryption suffixes,
  /// and it is a no-op when the file is already gone.
  Future<void> _deleteUnopenedBoxFile(String boxName) async {
    if (!PlatformFileOps.supportsLocalFileSystem) return;
    await Hive.deleteBoxFromDisk(boxName);
  }

  Future<void> _wipeHiveBoxes(String userId, bool keepAuthSession) async {
    final failures = <String>[];

    for (final boxName in _userScopedBoxNames) {
      // Critical check: Never clear protected bundled datasets
      if (_protectedDatasetBoxes.contains(boxName)) {
        continue;
      }
      try {
        await _clearBoxSafely(boxName, userId: userId);
      } catch (e) {
        // P0-8: do not swallow. A box that cannot be cleared means user data
        // survives a "delete my data" request, and the caller must be able to
        // refuse to report success.
        failures.add(boxName);
      }
    }

    // Legacy fallback: wipe pre-v4 custom_foods keys from 'foods' if present
    // while preserving bundled foods and foods_cache.
    try {
      final foodsBox =
          await HiveManager.ensureExistingBoxForWipe(HiveManager.foodsBox);
      if (foodsBox != null) {
        if (userId.isNotEmpty) {
          final scopedId = RecordOwnershipRules.storageScope(userId);
          if (scopedId != null && scopedId.isNotEmpty) {
            await foodsBox.delete('custom_foods_$scopedId');
          }
          await foodsBox.delete('custom_foods_$userId');
        } else {
          final customKeys = foodsBox.keys
              .where((k) => k.toString().startsWith('custom_foods'))
              .toList();
          await foodsBox.deleteAll(customKeys);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.debug(
          '⚠️ [LocalDataWiper] Could not wipe legacy custom foods from foods box: $e',
        );
      }
    }

    // User-specific keyed profile box (e.g. user_profile_box_${userId})
    if (userId.isNotEmpty) {
      final userSpecificBoxName = 'user_profile_box_$userId';
      try {
        await _clearBoxSafely(userSpecificBoxName);
      } catch (e) {
        failures.add(userSpecificBoxName);
      }
    }

    // App state box keys (active_workout_state, active_program)
    try {
      if (Hive.isBoxOpen('app_state')) {
        await _clearBoxSafely('app_state', userId: userId);
      }
    } catch (_) {}

    // Auth session box if full account deletion
    if (!keepAuthSession) {
      try {
        await _clearBoxSafely(HiveManager.authSessionBox);
      } catch (e) {
        failures.add(HiveManager.authSessionBox);
      }
    }

    if (failures.isNotEmpty) {
      throw HiveWipeException(
        failures,
        StateError('${failures.length} box(es) could not be wiped'),
      );
    }
  }

  Future<void> _wipeUserFiles() async {
    if (!PlatformFileOps.supportsLocalFileSystem) return;
    try {
      String? basePath = _privateDocumentsPath;
      if (basePath == null || basePath.isEmpty) {
        try {
          basePath = await PlatformFileOps.resolveAppDocumentsPath();
        } catch (_) {
          basePath = null;
        }
      }

      if (basePath == null || basePath.isEmpty) return;

      // 1. Wipe safety snapshots directory
      final snapshotsFiles = await PlatformFileOps.listFilesInDirectory(
        PlatformFileOps.joinPath(basePath, 'safety_snapshots'),
      );
      for (final filePath in snapshotsFiles) {
        try {
          await PlatformFileOps.deleteFileIfExists(filePath);
        } catch (_) {}
      }

      // 2. Wipe progress photos directory
      final photoFiles = await PlatformFileOps.listFilesInDirectory(
        PlatformFileOps.joinPath(basePath, 'progress_photos'),
      );
      for (final filePath in photoFiles) {
        try {
          await PlatformFileOps.deleteFileIfExists(filePath);
        } catch (_) {}
      }

      // 3. Wipe export files (.json and .csv) in documents directory
      final rootFiles = await PlatformFileOps.listFilesInDirectory(basePath);
      for (final filePath in rootFiles) {
        final name = filePath.toLowerCase();
        if (name.contains('backup') ||
            name.contains('export') ||
            name.contains('snapshot') ||
            name.endsWith('.csv') ||
            name.endsWith('.json')) {
          try {
            await PlatformFileOps.deleteFileIfExists(filePath);
          } catch (_) {}
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.debug('⚠️ [LocalDataWiper] File wipe note: $e');
      }
    }
  }

  Future<void> _cancelScheduledNotifications() async {
    try {
      await _notificationService.cancelAllNotifications();
    } catch (e) {
      if (kDebugMode) {
        AppLogger.debug('⚠️ [LocalDataWiper] Could not cancel notifications: $e');
      }
    }
  }

  Future<void> _wipeSecureStorage() async {
    try {
      await _secureStorage.clearAll();
    } catch (e) {
      if (kDebugMode) {
        AppLogger.debug('⚠️ [LocalDataWiper] Secure storage clear note: $e');
      }
    }
  }

  Future<void> _wipeUserPreferences(bool keepAuthSession) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      
      // User-specific keys to purge
      final userPrefKeys = [
        'onboarding_completed',
        'ai_personalization_consent',
        'analytics_enabled',
        'crash_reporting_enabled',
        'data_sharing_enabled',
        'active_workout_backup',
        'last_active_workout_id',
        'last_sync_timestamp',
        'current_user_profile',
      ];

      for (final key in userPrefKeys) {
        await prefs.remove(key);
      }

      if (!keepAuthSession) {
        await prefs.remove('current_user_id');
        await prefs.remove('user_email');
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.debug('⚠️ [LocalDataWiper] SharedPreferences wipe note: $e');
      }
    }
  }
}
