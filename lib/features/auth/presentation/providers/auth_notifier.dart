import 'package:progression_tracker/core/utils/app_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:progression_tracker/features/auth/data/datasources/auth_session_storage.dart';
import 'package:progression_tracker/features/auth/data/services/local_sample_data_seeder.dart';
import 'package:progression_tracker/features/auth/domain/entities/user.dart';
import 'package:progression_tracker/features/auth/domain/usecases/sign_in_use_case.dart';
import 'package:progression_tracker/features/auth/domain/usecases/sign_out_use_case.dart';
import 'package:progression_tracker/features/auth/domain/usecases/sign_up_use_case.dart';
import 'package:progression_tracker/features/auth/presentation/providers/auth_provider.dart';
import 'package:progression_tracker/core/providers/analytics_provider.dart';

/// Auth state
class AuthState {
  final bool isLoading;
  final User? user;
  final String? error;
  final bool isAuthenticated;

  const AuthState({
    this.isLoading = false,
    this.user,
    this.error,
    this.isAuthenticated = false,
  });

  /// Sentinel meaning "leave [error] unchanged".
  ///
  /// P1-13 (remediation). Before this, `copyWith` passed `error: error` with no
  /// `?? this.error` fallback, so **every** call that omitted `error` silently
  /// cleared it — e.g. the `state.copyWith(user:…, isAuthenticated:true,
  /// isLoading:false)` on session restore wiped any error the UI was showing,
  /// and `clearError()` was indistinguishable from any other transition.
  ///
  /// Now the default preserves the error and passing `error: null` clears it,
  /// so both intents are expressible. All 17 existing call sites keep their
  /// current behaviour except the ones that genuinely wanted a cleared error,
  /// which already passed `error: null` explicitly.
  static const Object _keepError = Object();

  AuthState copyWith({
    bool? isLoading,
    User? user,
    Object? error = _keepError,
    bool? isAuthenticated,
  }) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      user: user ?? this.user,
      error: identical(error, _keepError) ? this.error : error as String?,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
    );
  }
}

/// Auth notifier
class AuthNotifier extends Notifier<AuthState> {
  AuthNotifier({
    SignUpUseCase? signUpUseCase,
    SignInUseCase? signInUseCase,
    SignOutUseCase? signOutUseCase,
  })  : _injectedSignUpUseCase = signUpUseCase,
        _injectedSignInUseCase = signInUseCase,
        _injectedSignOutUseCase = signOutUseCase;

  final SignUpUseCase? _injectedSignUpUseCase;
  final SignInUseCase? _injectedSignInUseCase;
  final SignOutUseCase? _injectedSignOutUseCase;

  late SignUpUseCase _signUpUseCase;
  late SignInUseCase _signInUseCase;
  late SignOutUseCase _signOutUseCase;
  bool _disposed = false;

  @override
  AuthState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
    });
    _signUpUseCase = _injectedSignUpUseCase ?? ref.watch(signUpUseCaseProvider);
    _signInUseCase = _injectedSignInUseCase ?? ref.watch(signInUseCaseProvider);
    _signOutUseCase =
        _injectedSignOutUseCase ?? ref.watch(signOutUseCaseProvider);

    // Check for existing session on initialization
    _checkExistingSession();
    return const AuthState();
  }

  /// Check for existing session on app start
  Future<void> _checkExistingSession() async {
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] Checking for existing session...');
    }

    try {
      // Try to get current user from repository (which checks session storage)
      final user = await _signInUseCase.repository.getCurrentUser();
      if (_disposed) return;

      if (user != null) {
        if (kDebugMode) {
          AppLogger.debug('✅ [Auth] Found existing session');
          AppLogger.debug('🔍 [Auth] User ID: ${_sanitizeUserId(user.id)}');
        }

        state = state.copyWith(
          user: user,
          isAuthenticated: true,
          isLoading: false,
        );
      } else {
        if (kDebugMode) {
          AppLogger.debug('📊 [Auth] No existing session found');
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.debug('⚠️ [Auth] Error checking session: $e');
      }
      // Don't set error state, just continue as unauthenticated
    }
  }

  /// Sign up with email and password
  Future<void> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] Starting sign up...');
      AppLogger.debug('🔍 [Auth] Email domain: ${_sanitizeEmail(email)}');
    }

    state = state.copyWith(isLoading: true, error: null);
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] State set to loading');
    }

    try {
      final user = await _signUpUseCase.call(
        email: email,
        password: password,
        displayName: displayName,
      );

      if (kDebugMode) {
        AppLogger.debug('✅ [Auth] Sign up successful');
        AppLogger.debug('🔍 [Auth] User ID: ${_sanitizeUserId(user.id)}');
      }

      state = state.copyWith(
        isLoading: false,
        user: user,
        isAuthenticated: true,
        error: null,
      );
      
      // Track sign up event
      try {
        final analytics = ref.read(analyticsServiceProvider);
        await analytics.logSignUp('email');
        if (kDebugMode) {
          AppLogger.debug('📊 [Analytics] Sign up event logged');
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.debug('⚠️ [Analytics] Failed to log sign up event: $e');
        }
      }
      
      if (kDebugMode) {
        AppLogger.debug('✅ [Auth] State set to authenticated');
      }
    } catch (e, stackTrace) {
      if (kDebugMode) {
        AppLogger.debug('❌ [Auth] Sign up failed: $e');
        AppLogger.debug('🔍 [Auth] Stack trace: $stackTrace');
      }
      
      state = state.copyWith(
        isLoading: false,
        error: _getUserFriendlyError(e.toString()),
      );
      
      if (kDebugMode) {
        AppLogger.debug('📊 [Auth] State set to error');
      }
      rethrow;
    }
  }

  /// Sign in with email and password
  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] Starting sign in...');
      AppLogger.debug('🔍 [Auth] Email domain: ${_sanitizeEmail(email)}');
    }

    state = state.copyWith(isLoading: true, error: null);
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] State set to loading');
    }

    try {
      final user = await _signInUseCase.call(
        email: email,
        password: password,
      );

      if (kDebugMode) {
        AppLogger.debug('✅ [Auth] Sign in successful');
        AppLogger.debug('🔍 [Auth] User ID: ${_sanitizeUserId(user.id)}');
      }

      state = state.copyWith(
        isLoading: false,
        user: user,
        isAuthenticated: true,
        error: null,
      );
      
      // Track login event
      try {
        final analytics = ref.read(analyticsServiceProvider);
        await analytics.logLogin('email');
        if (kDebugMode) {
          AppLogger.debug('📊 [Analytics] Login event logged');
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.debug('⚠️ [Analytics] Failed to log login event: $e');
        }
      }
      
      if (kDebugMode) {
        AppLogger.debug('✅ [Auth] State set to authenticated');
      }
    } catch (e, stackTrace) {
      if (kDebugMode) {
        AppLogger.debug('❌ [Auth] Sign in failed: $e');
        AppLogger.debug('🔍 [Auth] Stack trace: $stackTrace');
      }
      
      state = state.copyWith(
        isLoading: false,
        error: _getUserFriendlyError(e.toString()),
      );
      
      if (kDebugMode) {
        AppLogger.debug('📊 [Auth] State set to error');
      }
      rethrow;
    }
  }

  /// Sign in with Google
  Future<void> signInWithGoogle() async {
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] Starting Google sign in...');
    }

    state = state.copyWith(isLoading: true, error: null);
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] State set to loading');
    }

    try {
      // Use repository directly for Google sign in
      final user = await _signInUseCase.repository.signInWithGoogle();

      if (kDebugMode) {
        AppLogger.debug('✅ [Auth] Google sign in successful');
        AppLogger.debug('🔍 [Auth] User ID: ${_sanitizeUserId(user.id)}');
      }

      state = state.copyWith(
        isLoading: false,
        user: user,
        isAuthenticated: true,
        error: null,
      );
      
      // Track login event
      try {
        final analytics = ref.read(analyticsServiceProvider);
        await analytics.logLogin('google');
        if (kDebugMode) {
          AppLogger.debug('📊 [Analytics] Google login event logged');
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.debug('⚠️ [Analytics] Failed to log login event: $e');
        }
      }
      
      if (kDebugMode) {
        AppLogger.debug('✅ [Auth] State set to authenticated');
      }
    } catch (e, stackTrace) {
      if (kDebugMode) {
        AppLogger.debug('❌ [Auth] Google sign in failed: $e');
        AppLogger.debug('🔍 [Auth] Stack trace: $stackTrace');
      }
      
      // Check if error is due to genuine user cancellation (never broad 'user')
      final errorMessage = e.toString().toLowerCase();
      final isCancelled = errorMessage.contains('cancel') ||
                         errorMessage.contains('abort') ||
                         errorMessage.contains('popup-closed-by-user');
      
      state = state.copyWith(
        isLoading: false,
        error: isCancelled ? null : _getUserFriendlyError(e.toString()),
      );
      
      if (kDebugMode) {
        if (isCancelled) {
          AppLogger.debug('📊 [Auth] User cancelled Google sign in');
        } else {
          AppLogger.debug('📊 [Auth] State set to error');
        }
      }
      
      // Only rethrow if not cancelled
      if (!isCancelled) {
        rethrow;
      }
    }
  }

  /// Continue offline in Local-Only Guest Mode (persisted locally in encrypted Hive).
  /// Never invokes cloud endpoints or mock cloud credentials.
  Future<void> signInAsLocalGuest() async {
    state = state.copyWith(isLoading: true, error: null);
    final now = DateTime.now();
    final guestUser = User(
      id: kLocalGuestUserId,
      email: 'local@device.offline',
      displayName: 'Local Athlete',
      photoUrl: null,
      createdAt: now,
      updatedAt: now,
    );
    try {
      if (Hive.isBoxOpen('auth_session')) {
        await AuthSessionStorage().saveSession(guestUser);
      }
    } catch (_) {}

    state = state.copyWith(
      isLoading: false,
      user: guestUser,
      isAuthenticated: true,
      error: null,
    );
  }

  /// Enter Interactive Demo Showcase (persisted locally with sample workouts,
  /// 18-region Body Map recovery states, weight trends, and nutrition targets).
  Future<void> signInAsDemoShowcase() async {
    state = state.copyWith(isLoading: true, error: null);
    final now = DateTime.now();
    final demoUser = User(
      id: kLocalDemoUserId,
      email: 'showcase@device.offline',
      displayName: 'Alex Rivera',
      photoUrl: null,
      createdAt: now,
      updatedAt: now,
    );
    try {
      if (Hive.isBoxOpen('auth_session')) {
        await AuthSessionStorage().saveSession(demoUser);
      }
      await const LocalSampleDataSeeder().seedDemoShowcaseIfEmpty();
    } catch (_) {}

    state = state.copyWith(
      isLoading: false,
      user: demoUser,
      isAuthenticated: true,
      error: null,
    );
  }

  /// Sign out
  Future<void> signOut() async {
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] Starting sign out...');
      if (state.user != null) {
        AppLogger.debug('🔍 [Auth] Current user ID: ${_sanitizeUserId(state.user!.id)}');
      }
    }

    state = state.copyWith(isLoading: true, error: null);
    if (kDebugMode) {
      AppLogger.debug('📊 [Auth] State set to loading');
    }

    try {
      await _signOutUseCase.call();

      if (kDebugMode) {
        AppLogger.debug('✅ [Auth] Sign out successful');
      }

      state = const AuthState(
        isLoading: false,
        user: null,
        isAuthenticated: false,
        error: null,
      );
      
      // Track logout event
      try {
        final analytics = ref.read(analyticsServiceProvider);
        await analytics.logLogout();
        if (kDebugMode) {
          AppLogger.debug('📊 [Analytics] Logout event logged');
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.debug('⚠️ [Analytics] Failed to log logout event: $e');
        }
      }
      
      if (kDebugMode) {
        AppLogger.debug('✅ [Auth] State set to unauthenticated');
      }
    } catch (e, stackTrace) {
      if (kDebugMode) {
        AppLogger.debug('❌ [Auth] Sign out failed: $e');
        AppLogger.debug('🔍 [Auth] Stack trace: $stackTrace');
      }
      
      state = state.copyWith(
        isLoading: false,
        error: _getUserFriendlyError(e.toString()),
      );
      
      if (kDebugMode) {
        AppLogger.debug('📊 [Auth] State set to error');
      }
      rethrow;
    }
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Convert technical errors to user-friendly messages
  String _getUserFriendlyError(String error) {
    final lower = error.toLowerCase();
    if (lower.contains('weak-password') || lower.contains('too weak')) {
      return 'Password is too weak. Use at least 6 characters.';
    } else if (lower.contains('email-already-in-use') || lower.contains('already exists')) {
      return 'This email is already registered. Try logging in instead.';
    } else if (lower.contains('invalid-email') || lower.contains('not valid')) {
      return 'Please enter a valid email address.';
    } else if (lower.contains('user-not-found') || lower.contains('no user found')) {
      return 'No account found with this email. Please sign up first.';
    } else if (lower.contains('wrong-password') || lower.contains('wrong password') || lower.contains('invalid-credential')) {
      return 'Incorrect email or password. Please try again.';
    } else if (lower.contains('operation-not-allowed') || lower.contains('not enabled')) {
      return 'Email/Password sign-in is disabled in Firebase Console (project ironflow-5b79d > Authentication > Sign-in method). Enable it there, or tap Continue Offline below.';
    } else if (lower.contains('unauthorized-domain') || lower.contains('origin_mismatch')) {
      return 'Google Sign-In requires localhost in Firebase Authorized Domains, or tap Continue Offline below.';
    } else if (lower.contains('popup-closed') || lower.contains('closed before completing')) {
      return 'Sign-in popup was closed before completing authentication.';
    } else if (lower.contains('popup-blocked') || lower.contains('blocked by your browser') || lower.contains('cross-origin-opener-policy')) {
      return 'Google sign-in popup was blocked by browser cross-origin policy. Please allow popups or use email sign-in.';
    } else if (lower.contains('cancelled')) {
      return 'Sign in was cancelled.';
    } else if (lower.contains('network')) {
      return 'Network error. Please check your connection.';
    } else if (lower.contains('google sign-in') || lower.contains('not configured')) {
      return 'Google Sign-In is not configured yet for this domain. Please enable Google in Firebase Console.';
    } else if (lower.contains('apple sign-in')) {
      return 'Apple Sign-In is not available yet. Please use email/password.';
    } else {
      final cleaned = error.replaceAll('Exception: ', '').trim();
      return cleaned.isNotEmpty ? cleaned : 'An error occurred. Please try again.';
    }
  }

  /// Sanitize email address for logging (show only domain)
  String _sanitizeEmail(String email) {
    final parts = email.split('@');
    if (parts.length != 2) return '[invalid-email]';
    return '***@${parts[1]}';
  }

  /// Sanitize user ID for logging (show only first/last chars)
  String _sanitizeUserId(String userId) {
    if (userId.length < 8) return '[id]';
    return '${userId.substring(0, 4)}...${userId.substring(userId.length - 4)}';
  }
}

/// Auth notifier provider
final authNotifierProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);

/// The signed-in user's id, or null while signed out.
///
/// This is the synchronous identity seam for user-scoped providers. It
/// deliberately preserves the existing `authNotifierProvider.select`
/// behaviour; ownership filtering remains the responsibility of the
/// repositories and providers that consume this value.
final currentUserIdProvider = Provider<String?>((ref) {
  return ref.watch(
    authNotifierProvider.select((state) => state.user?.id),
  );
});
