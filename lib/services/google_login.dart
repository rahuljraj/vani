// lib/services/google_login.dart

import 'package:google_sign_in/google_sign_in.dart';

import '../core/debug_log.dart';

/// Google's own window for choosing an account. VANI never sees the password.
class GoogleLogin {
  /// Google's proof of who the user is, or null if there is none. Android
  /// reports some setup mistakes as if the user had cancelled, so the reason
  /// for a null can't be told for sure.
  ///
  /// The proof holds [nonce], so it can't be used for any other login.
  Future<String?> proof({required String clientId, required String nonce}) async {
    final google = GoogleSignIn.instance;
    try {
      // The package wants initialize() only once, but that would mean the same
      // nonce for every login. On Android a second call just replaces the
      // values. Check that again before updating google_sign_in_android.
      await google.initialize(serverClientId: clientId, nonce: nonce);
      return (await google.authenticate()).authentication.idToken;
    } on GoogleSignInException catch (e) {
      debugLog('Google login: ${e.code.name} ${e.description}');
      return null;
    }
  }

  /// So that Google asks which account to use next time.
  Future<void> forget() => GoogleSignIn.instance.signOut();
}
