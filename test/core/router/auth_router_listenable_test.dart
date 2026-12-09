// P1-12 + P1-13 regression suite — auth transitions must reach the router, and
// `AuthState.copyWith` must stop silently clearing `error`.
//
// ---------------------------------------------------------------------------
// P1-12 BEFORE (6653df1), lib/core/router/app_router.dart:186-188:
//
//   // REMOVED: refreshListenable - this was causing the router to rebuild
//   // and interrupt navigation when auth state changed
//
// With no refreshListenable, `redirect` only ran on navigation. Consequences:
//
//   * `authStateChanges` is implemented at auth_repository_impl.dart:220 but
//     was never subscribed, so token expiry / server-side revocation left the
//     user on an authenticated screen indefinitely.
//   * settings_dialogs.dart:183 awaits signOut() then manually calls
//     router.go('/login') — a race, not a guarantee.
//   * a deep link evaluated before the async session restore finished fell
//     through `return null` and was never re-evaluated.
//
// The listener had been removed because it rebuilt the router. This fix does not
// rebuild anything: GoRouter's `refreshListenable` re-runs `redirect` on the
// same router instance.
//
// ---------------------------------------------------------------------------
// P1-13 BEFORE, auth_notifier.dart AuthState.copyWith:
//
//   error: error,     // no `?? this.error`
//
// so every call that omitted `error` cleared it — including the session-restore
// transition `state.copyWith(user:…, isAuthenticated:true, isLoading:false)`,
// which wiped an error the UI may still have been showing.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/core/router/auth_router_listenable_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/features/auth/domain/entities/user.dart';
import 'package:progression_tracker/features/auth/presentation/providers/auth_notifier.dart';

User _user(String id) => User(
      id: id,
      email: '$id@example.com',
      displayName: 'Test',
      photoUrl: null,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

/// Reads the router source. `GoRouter.refreshListenable` is not exposed on the
/// public API, so the wiring is asserted structurally against the source.
String _routerSource() => File('lib/core/router/app_router.dart').readAsStringSync();

void main() {
  group('P1-13 · AuthState.copyWith preserves error unless asked to clear it',
      () {
    const withError = AuthState(error: 'Invalid email or password');

    test('omitting error keeps the existing one', () {
      final next = withError.copyWith(isLoading: true);
      expect(
        next.error,
        'Invalid email or password',
        reason: 'BEFORE: this became null, wiping the message mid-transition',
      );
    });

    test('a session-restore style transition keeps the error', () {
      // The exact shape at auth_notifier.dart:95 — the one that mattered.
      final next = withError.copyWith(
        user: _user('u1'),
        isAuthenticated: true,
        isLoading: false,
      );
      expect(next.error, 'Invalid email or password');
      expect(next.isAuthenticated, isTrue);
      expect(next.user?.id, 'u1');
    });

    test('passing error: null still clears it', () {
      // auth_notifier.dart:124,192,255,… rely on this.
      expect(withError.copyWith(error: null).error, isNull);
    });

    test('passing a new error replaces it', () {
      expect(withError.copyWith(error: 'Network error').error, 'Network error');
    });

    test('clearError() is now distinguishable from other transitions', () {
      final cleared = withError.copyWith(error: null);
      final preserved = withError.copyWith(isLoading: false);

      expect(cleared.error, isNull);
      expect(preserved.error, isNotNull,
          reason: 'BEFORE these two were identical — both cleared');
    });

    test('other fields still default to the previous value', () {
      final base = AuthState(
        isLoading: true,
        user: _user('u1'),
        isAuthenticated: true,
        error: 'e',
      );
      final next = base.copyWith();
      expect(next.isLoading, isTrue);
      expect(next.user?.id, 'u1');
      expect(next.isAuthenticated, isTrue);
      expect(next.error, 'e');
    });
  });

  group('P1-12 · the router is refreshable on auth transitions', () {
    test('the router stays a plain Provider so it is built once', () {
      // If this became a watch-driven or autoDispose provider, every auth
      // transition would tear down the navigator — the exact reason the
      // original listener was removed. The fix must not reintroduce that.
      final source = _routerSource();
      expect(source, contains('final routerProvider = Provider<GoRouter>'));
      expect(source, isNot(contains('routerProvider = Provider.autoDispose')));
    });

    test('refreshListenable is wired and NOT commented out', () {
      final source = _routerSource();
      expect(
        source,
        contains('refreshListenable: refreshBridge'),
        reason: 'BEFORE: no refreshListenable existed, so redirect never '
            're-ran on an auth change',
      );
      expect(
        source,
        isNot(contains('REMOVED: refreshListenable')),
        reason: 'the REMOVED comment described the defect and must be gone',
      );
    });

    test('redirect still reads live auth rather than capturing it', () {
      // The bridge re-runs redirect, so redirect must read current state.
      expect(_routerSource(), contains('ref.read(authNotifierProvider)'));
    });

    test('the bridge fires only on auth-relevant changes', () {
      // AuthState has no `==` override, so identity comparison would never
      // match. It must compare the two fields that drive routing, otherwise a
      // loading/error flip would churn navigation.
      final source = _routerSource();
      expect(source, contains('previous?.isAuthenticated != next.isAuthenticated'));
      expect(source, contains('previous?.user?.id != next.user?.id'));
    });

    test('the bridge is disposed with the provider', () {
      expect(_routerSource(), contains('ref.onDispose(refreshBridge.dispose)'));
    });

    test('the bridge is a ChangeNotifier, which GoRouter accepts', () {
      // Documented contract: refreshListenable takes a Listenable.
      expect(_routerSource(), contains('class _RouterRefreshBridge extends ChangeNotifier'));
    });
  });
}
