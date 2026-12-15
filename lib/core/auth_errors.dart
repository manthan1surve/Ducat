import 'package:firebase_auth/firebase_auth.dart';

/// Maps authentication exceptions into clear, actionable user-facing messages.
String formatAuthError(Object error, {required bool isLogin}) {
  if (error is FirebaseAuthException) {
    return formatAuthErrorCode(
      error.code,
      rawMessage: error.message,
      isLogin: isLogin,
    );
  }
  return isLogin ? 'Login failed: $error' : 'Registration failed: $error';
}

/// Maps a Firebase Auth error code to a readable message.
String formatAuthErrorCode(
  String code, {
  String? rawMessage,
  required bool isLogin,
}) {
  switch (code.toLowerCase()) {
    case 'user-not-found':
      return "User doesn't exist. Please sign up first.";
    case 'invalid-credential':
    case 'invalid_login_credentials':
      return isLogin
          ? "User doesn't exist or incorrect password. Please sign up first if you haven't registered."
          : 'Invalid credentials. Please try again.';
    case 'wrong-password':
      return 'Incorrect password. Please try again.';
    case 'invalid-email':
      return 'Please enter a valid email address.';
    case 'email-already-in-use':
      return 'An account with this email already exists. Please sign in instead.';
    case 'weak-password':
      return 'Password is too weak. Please use at least 6 characters.';
    case 'user-disabled':
      return 'This account has been disabled.';
    case 'too-many-requests':
      return 'Too many attempts. Please wait a moment and try again.';
    case 'network-request-failed':
      return 'Network error. Please check your internet connection.';
    case 'operation-not-allowed':
      return 'This sign-in method is currently unavailable.';
    default:
      final detail = (rawMessage != null && rawMessage.trim().isNotEmpty)
          ? rawMessage.trim()
          : code;
      return isLogin ? 'Login failed: $detail' : 'Registration failed: $detail';
  }
}
