import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/app_logger.dart';
import '../models/models.dart';

/// Handles `@username` claiming, minimal `public_profiles` publishing, and
/// privacy-safe user discovery (by `@username` or display name only).
class SocialDirectoryService {
  final FirebaseFirestore _db;

  SocialDirectoryService(this._db);

  static final RegExp usernameRegex = RegExp(r'^[a-z0-9_]{3,20}$');

  static String _resolveDisplayName(AppUser u) {
    final trimmedName = u.name?.trim() ?? '';
    if (trimmedName.isNotEmpty) return trimmedName;
    return u.email.contains('@') ? u.email.split('@').first : 'Ducat User';
  }

  /// Atomically claims a unique, immutable (set-once) username.
  /// Returns `null` on success or a user-facing error message on failure.
  Future<String?> claimUsername({
    required AppUser user,
    required String rawUsername,
    required void Function(String username) onUsernameResolved,
  }) async {
    final currentUsername = user.username;
    if (currentUsername != null && currentUsername.isNotEmpty) {
      return 'Username is already set and cannot be changed.';
    }

    final normalized =
        rawUsername.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
    if (!usernameRegex.hasMatch(normalized)) {
      return 'Use 3–20 lowercase letters, numbers, or underscores.';
    }

    try {
      final unameRef = _db.collection('usernames').doc(normalized);
      final userRef = _db.collection('users').doc(user.uid);
      final pubRef = _db.collection('public_profiles').doc(user.uid);
      final displayName = _resolveDisplayName(user);

      await _db.runTransaction((txn) async {
        final existingUname = await txn.get(unameRef);
        if (existingUname.exists) {
          throw StateError('USERNAME_TAKEN');
        }
        final userSnap = await txn.get(userRef);
        final currentCloudUname =
            (userSnap.data()?['username'] ?? '').toString().trim();
        if (currentCloudUname.isNotEmpty) {
          throw StateError('ALREADY_SET:$currentCloudUname');
        }

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        txn.set(unameRef, {
          'uid': user.uid,
          'username': normalized,
          'createdAt': nowMs,
        });
        txn.set(userRef, {'username': normalized}, SetOptions(merge: true));
        txn.set(pubRef, {
          'uid': user.uid,
          'username': normalized,
          'usernameLower': normalized,
          'name': displayName,
          'nameLower': displayName.toLowerCase(),
          'updatedAt': nowMs,
        });
      }).timeout(const Duration(seconds: 12));

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('profile_username_${user.uid}', normalized);
      onUsernameResolved(normalized);
      return null;
    } on StateError catch (e) {
      if (e.message == 'USERNAME_TAKEN') {
        return '@$normalized is already taken. Try another username.';
      }
      if (e.message.startsWith('ALREADY_SET:')) {
        final existing = e.message.substring('ALREADY_SET:'.length);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('profile_username_${user.uid}', existing);
        onUsernameResolved(existing);
        return 'Your username is already locked as @$existing.';
      }
      return e.message;
    } catch (e) {
      AppLogger.log('SocialDirectoryService', 'claimUsername error', error: e);
      return 'Could not claim username. Check connection and try again.';
    }
  }

  /// Publishes a minimal public profile (`public_profiles/{uid}`) so other
  /// signed-in Ducat users can find and follow this account for quick splits.
  /// Contains NO financial data or raw email.
  Future<void> publishPublicProfile({
    required AppUser user,
    required void Function(String username) onUsernameResolved,
  }) async {
    try {
      String? uname = user.username;
      if (uname == null || uname.isEmpty) {
        final userSnap = await _db.collection('users').doc(user.uid).get();
        final cloudUname =
            (userSnap.data()?['username'] ?? '').toString().trim();
        if (cloudUname.isNotEmpty) {
          uname = cloudUname;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('profile_username_${user.uid}', cloudUname);
          onUsernameResolved(cloudUname);
        }
      }

      final displayName = _resolveDisplayName(user);
      await _db.collection('public_profiles').doc(user.uid).set({
        'uid': user.uid,
        'name': displayName,
        'nameLower': displayName.toLowerCase(),
        if (uname != null && uname.isNotEmpty) 'username': uname,
        if (uname != null && uname.isNotEmpty)
          'usernameLower': uname.toLowerCase(),
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      AppLogger.log(
        'SocialDirectoryService',
        'Public profile publish skipped',
        error: e,
      );
    }
  }

  /// Searches Ducat users by `@username` (exact or prefix) or display name via
  /// `usernames` and `public_profiles`.
  Future<List<FriendModel>> searchAppUsers({
    required String currentUid,
    required String rawQuery,
  }) async {
    final q = rawQuery.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
    if (q.length < 2) return const [];

    try {
      final col = _db.collection('public_profiles');
      final results = <String, FriendModel>{};

      if (usernameRegex.hasMatch(q)) {
        final unameDoc = await _db.collection('usernames').doc(q).get();
        if (unameDoc.exists) {
          final targetUid = (unameDoc.data()?['uid'] ?? '').toString();
          if (targetUid.isNotEmpty && targetUid != currentUid) {
            final pubDoc = await col.doc(targetUid).get();
            final data = pubDoc.data() ?? const <String, dynamic>{};
            final uname = (data['username'] ?? q).toString().trim();
            final name = (data['name'] ?? uname).toString().trim();
            results[targetUid] = FriendModel(
              id: 'uid_$targetUid',
              name: name.isNotEmpty ? name : uname,
              username: uname,
              linkedUid: targetUid,
              createdAt: DateTime.now().millisecondsSinceEpoch,
            );
          }
        }
      }

      final snaps = await Future.wait([
        col
            .where('usernameLower', isGreaterThanOrEqualTo: q)
            .where('usernameLower', isLessThanOrEqualTo: '$q\uf8ff')
            .limit(10)
            .get(),
        col
            .where('nameLower', isGreaterThanOrEqualTo: q)
            .where('nameLower', isLessThanOrEqualTo: '$q\uf8ff')
            .limit(10)
            .get(),
      ]).timeout(const Duration(seconds: 10));

      for (final snap in snaps) {
        for (final doc in snap.docs) {
          final uid = doc.id;
          if (uid == currentUid) continue;
          final data = doc.data();
          final name = (data['name'] ?? '').toString().trim();
          final uname = (data['username'] ?? '').toString().trim();
          if (name.isEmpty && uname.isEmpty) continue;
          results[uid] = FriendModel(
            id: 'uid_$uid',
            name: name.isNotEmpty ? name : uname,
            username: uname,
            linkedUid: uid,
            createdAt: DateTime.now().millisecondsSinceEpoch,
          );
        }
      }
      return results.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } catch (e) {
      AppLogger.log('SocialDirectoryService', 'searchAppUsers error', error: e);
      return const [];
    }
  }
}
