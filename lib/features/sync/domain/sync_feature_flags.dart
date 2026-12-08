/// Compile-time feature flags for cloud sync.
///
/// Extracted from `SyncService` during remediation (P0-6) for two reasons:
///
/// 1. `sync_service.dart` was pushed over the 800-line architecture guard by the
///    explanatory comment this flag needs. The guard counts physical lines, and
///    the rule is to extract rather than trim.
/// 2. A build-time flag that gates a network path is worth finding on its own,
///    without reading a 800-line service to discover it.
library;

/// Compile-time default for cloud sync.
///
/// ## Why this is `false`
///
/// It was `true` until remediation. That shipped production builds with cloud
/// sync enabled even though:
///
/// * there is **no test proving a round trip.** The write-side wiring is real —
///   `SyncedWorkoutRepository` plus the nutrition/body/program provider
///   callbacks enqueue a `SyncAction` on every write, and
///   `syncServiceProvider` initialises `SyncService`, listens to
///   `currentUserIdProvider` and drains the outbox via `syncAll()`. But nothing
///   asserts that a saved workout becomes a Firestore document carrying the
///   right `userId`.
/// * **CI had never executed a single test** before this remediation (P0-1).
///
/// Owner default D1 says: flag it off and say so, rather than advertise a path
/// nobody has proven works. Flipping it back is a one-line change once an
/// emulator round-trip test exists and CI is green.
///
/// The flag is combine-and-gated at the call site with the remote
/// `isCloudSyncActive` kill switch, so there are three independent ways to keep
/// sync off: this compile-time default, the remote `cloud_sync_enabled` flag,
/// and the remote `kill_cloud_sync` switch.
///
/// Override at build time:
///
/// ```bash
/// flutter build appbundle --dart-define=ENABLE_CLOUD_SYNC=true
/// ```
const bool kDefaultCloudSyncEnabled =
    bool.fromEnvironment('ENABLE_CLOUD_SYNC', defaultValue: false);
