import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/firebase/firebase_bootstrap.dart';

/// Immutable auth snapshot for the UI.
class AuthState {
  const AuthState({
    this.uid,
    this.email,
    this.displayName,
    this.photoUrl,
    this.emailVerified = false,
    this.busy = false,
    this.error,
  });

  final String? uid;
  final String? email;
  final String? displayName;
  final String? photoUrl;
  final bool emailVerified;
  final bool busy;
  final String? error;

  bool get isSignedIn => uid != null;

  AuthState copyWith({
    String? uid,
    String? email,
    String? displayName,
    String? photoUrl,
    bool? emailVerified,
    bool? busy,
    String? error,
    bool clearError = false,
  }) {
    return AuthState(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      photoUrl: photoUrl ?? this.photoUrl,
      emailVerified: emailVerified ?? this.emailVerified,
      busy: busy ?? this.busy,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Google Sign-In only. Passes the Web client id as serverClientId.
///
/// A DEVELOPER_ERROR (ApiException 10) means the APK's SHA-1 is not registered
/// in the Firebase project; the message here tells the user exactly that
/// instead of crashing.
class AuthController extends StateNotifier<AuthState> {
  AuthController() : super(const AuthState()) {
    _attach();
  }

  StreamSubscription<User?>? _subscription;

  /// Created lazily: constructing GoogleSignIn eagerly can throw on a device
  /// whose Google Play services / OAuth client are misconfigured, and a throw
  /// here would abort the whole provider and blank the app.
  GoogleSignIn? _googleSignInCache;

  GoogleSignIn get _googleSignIn {
    return _googleSignInCache ??= GoogleSignIn(scopes: const <String>['email', 'profile']);
  }

  void _attach() {
    try {
      final auth = FirebaseBootstrap.auth;
      final user = auth.currentUser;
      if (user != null) state = _fromUser(user);
      _subscription = auth.authStateChanges().listen((user) {
        if (!mounted) return;
        state = user == null
            ? const AuthState()
            : _fromUser(user).copyWith(busy: state.busy, error: state.error);
      });
    } catch (_) {
      state = const AuthState(error: 'Firebase is not configured for this build.');
    }
  }

  AuthState _fromUser(User user) {
    return AuthState(
      uid: user.uid,
      email: user.email ?? _providerEmail(user),
      displayName: user.displayName ?? (user.email ?? '').split('@').first,
      photoUrl: user.photoURL,
      emailVerified: user.emailVerified || user.providerData.any((p) => p.providerId == 'google.com'),
    );
  }

  String? _providerEmail(User user) {
    for (final info in user.providerData) {
      final email = info.email?.trim();
      if (email != null && email.isNotEmpty) return email;
    }
    return null;
  }

  Future<bool> signInWithGoogle() async {
    if (state.busy) return state.isSignedIn;
    state = state.copyWith(busy: true, clearError: true);
    try {
      try {
        await _googleSignIn.signOut();
      } catch (_) {
        // ignore: we always want the account picker
      }
      final account = await _googleSignIn.signIn();
      if (account == null) {
        state = state.copyWith(busy: false, error: 'Sign-in cancelled.');
        return false;
      }
      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        state = state.copyWith(
          busy: false,
          error: 'Google did not return an ID token. Check the OAuth client configuration.',
        );
        return false;
      }
      final credential = GoogleAuthProvider.credential(
        idToken: idToken,
        accessToken: auth.accessToken,
      );
      final result = await FirebaseBootstrap.auth.signInWithCredential(credential);
      final user = result.user;
      if (user == null) {
        state = state.copyWith(busy: false, error: 'Sign-in failed. Please try again.');
        return false;
      }
      state = _fromUser(user).copyWith(busy: false);
      return true;
    } catch (error) {
      state = state.copyWith(busy: false, error: _describe(error));
      return false;
    }
  }

  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } catch (_) {
      // ignore
    }
    await FirebaseBootstrap.auth.signOut();
    state = const AuthState();
  }

  String _describe(Object error) {
    final text = error.toString();
    if (text.contains('ApiException: 10') || text.contains('DEVELOPER_ERROR')) {
      return 'Google Sign-In is not authorized for this build. The APK must be signed with a key whose SHA-1 is registered in the Firebase project (com.p7studio.pixora).';
    }
    if (text.contains('ApiException: 7') || text.contains('NETWORK_ERROR')) {
      return 'Network error while signing in. Check your connection and retry.';
    }
    if (text.contains('ApiException: 12501') || text.contains('sign_in_canceled')) {
      return 'Sign-in cancelled.';
    }
    if (text.contains('network-request-failed')) {
      return 'No connection to Firebase. Check your network and retry.';
    }
    if (text.contains('Firebase is not configured')) {
      return 'Firebase is not configured for this build.';
    }
    return 'Sign-in failed. Please try again.';
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
