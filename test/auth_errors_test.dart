import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_money_flutter/core/auth_errors.dart';

void main() {
  group('formatAuthError', () {
    test('returns user-not-found guidance on direct login', () {
      final msg = formatAuthError(
        FirebaseAuthException(code: 'user-not-found'),
        isLogin: true,
      );
      expect(msg, "User doesn't exist. Please sign up first.");
    });

    test('guides unregistered user on invalid-credential during direct login', () {
      final msg = formatAuthError(
        FirebaseAuthException(code: 'invalid-credential'),
        isLogin: true,
      );
      expect(msg, contains("User doesn't exist"));
      expect(msg, contains('sign up first'));
    });

    test('returns clear wrong-password and email-already-in-use messages', () {
      expect(
        formatAuthErrorCode('wrong-password', isLogin: true),
        'Incorrect password. Please try again.',
      );
      expect(
        formatAuthErrorCode('email-already-in-use', isLogin: false),
        'An account with this email already exists. Please sign in instead.',
      );
    });
  });
}
