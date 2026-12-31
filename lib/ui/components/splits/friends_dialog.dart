import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../models/models.dart';
import '../../../providers/app_provider.dart';
import '../../base/base_dialog.dart';
import '../../base/micro_animations.dart';
import '../loading_spinner.dart';
import '../validation_dialog.dart';

/// Opens a modal to search & follow Ducat users, add a manual friend name
/// (for someone not on the app), or manage your followed friends list.
/// Returns the newly followed or added [FriendModel] when triggered from
/// the Split dropdown selector.
Future<FriendModel?> showAddOrFollowFriendDialog(
  BuildContext context, {
  bool returnOnAdd = false,
}) {
  return showSmoothModalDialog<FriendModel>(
    context: context,
    builder: (dialogCtx) => _AddOrFollowFriendDialog(returnOnAdd: returnOnAdd),
  );
}

class _AddOrFollowFriendDialog extends StatefulWidget {
  final bool returnOnAdd;

  const _AddOrFollowFriendDialog({required this.returnOnAdd});

  @override
  State<_AddOrFollowFriendDialog> createState() =>
      _AddOrFollowFriendDialogState();
}

class _AddOrFollowFriendDialogState extends State<_AddOrFollowFriendDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _manualNameCtrl = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  List<FriendModel> _results = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _manualNameCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 2) {
      setState(() {
        _searching = false;
        _results = const [];
      });
      return;
    }

    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final matches = await context.read<AppProvider>().searchAppUsers(trimmed);
      if (!mounted) return;
      setState(() {
        _results = matches;
        _searching = false;
      });
    });
  }

  Future<void> _follow(FriendModel profile) async {
    final added = await context.read<AppProvider>().followAppUser(profile);
    if (!mounted || added == null) return;
    if (widget.returnOnAdd) {
      Navigator.of(context).pop(added);
    } else {
      showSuccessNotification(context, 'Following ${added.name}');
    }
  }

  Future<void> _addManual(String rawName) async {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) {
      showValidationDialog(context, 'Please enter a friend name.');
      return;
    }
    final added = await context.read<AppProvider>().addManualFriend(trimmed);
    if (!mounted || added == null) return;
    if (widget.returnOnAdd) {
      Navigator.of(context).pop(added);
    } else {
      _searchCtrl.clear();
      _manualNameCtrl.clear();
      setState(() => _results = const []);
      showSuccessNotification(context, 'Added ${added.name}');
    }
  }

  Future<void> _confirmRemoveFriend(
    BuildContext context,
    AppProvider provider,
    FriendModel friend, {
    required bool isLegacyOnly,
  }) async {
    final confirmed = await showSmoothModalDialog<bool>(
      context: context,
      builder: (dlgCtx) => GlassModalDialog(
        title: 'Delete ${friend.name}?',
        content: Text(
          isLegacyOnly
              ? 'This removes ${friend.name} and their split history from Splits. Existing account balances and transactions will not be changed.'
              : 'Remove ${friend.name} from your friends list? Your existing split history will be kept.',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            color: Colors.white70,
            fontSize: 13.5,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, false),
            child: Text('Cancel', style: GoogleFonts.inter(color: Colors.white70)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, true),
            child: Text(
              'Delete',
              style: GoogleFonts.inter(
                color: const Color(0xFFFF2E43),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (isLegacyOnly) {
      await provider.deleteFriendAndSplits(friend.friendKey);
    } else {
      await provider.removeFriend(friend.id);
    }
    if (mounted) {
      showSuccessNotification(this.context, 'Removed ${friend.name}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final savedFriends = context.select((AppProvider p) => p.friends);
    final friends =
        context.select((AppProvider p) => p.allSplitFriendChoices);
    final myUsername = context.select((AppProvider p) => p.user?.username);
    final savedIds = {for (final f in savedFriends) f.id};
    final followedUids = <String>{
      for (final f in savedFriends)
        if (f.linkedUid case final uid? when uid.isNotEmpty) uid,
    };
    final query = _searchCtrl.text.trim();
    final maxHeight = MediaQuery.sizeOf(context).height * 0.56;

    return GlassModalDialog(
      title: 'Friends',
      showCloseButton: true,
      scrollableContent: false,
      padding: const EdgeInsets.all(20),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: maxHeight,
          minWidth: double.infinity,
        ),
        child: CustomScrollView(
          shrinkWrap: true,
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (myUsername != null && myUsername.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.lock_outline_rounded,
                            color: Color(0xFF00FF66),
                            size: 13,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Your handle: @$myUsername',
                            style: GoogleFonts.inter(
                              color: Colors.white60,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: _onQueryChanged,
                      style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: Colors.white.withValues(alpha: 0.5),
                          size: 20,
                        ),
                        hintText: 'Search @username or name',
                        hintStyle: GoogleFonts.inter(
                          color: Colors.white.withValues(alpha: 0.35),
                          fontSize: 13,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'ADD MANUALLY (NOT ON APP)',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: TextField(
                            controller: _manualNameCtrl,
                            style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                            textInputAction: TextInputAction.done,
                            onSubmitted: _addManual,
                            decoration: InputDecoration(
                              prefixIcon: Icon(
                                Icons.person_add_alt_1_rounded,
                                color: Colors.white.withValues(alpha: 0.5),
                                size: 19,
                              ),
                              hintText: 'Enter friend name',
                              hintStyle: GoogleFonts.inter(
                                color: Colors.white.withValues(alpha: 0.35),
                                fontSize: 13,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TactileScale(
                        pressedScale: 0.94,
                        onTap: () => _addManual(_manualNameCtrl.text),
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(100),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Add',
                            style: GoogleFonts.inter(
                              color: Colors.black,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (query.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    TactileScale(
                      pressedScale: 0.97,
                      onTap: () => _addManual(query),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.person_add_alt_1_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Add "$query" (not on app)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_searching) ...[
                    const SizedBox(height: 16),
                    const SizedBox(
                      height: 36,
                      child: LoadingSpinner(size: 22, strokeWidth: 2.5),
                    ),
                  ],
                ],
              ),
            ),
            if (!_searching && _results.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 8),
                  child: Text(
                    'ON DUCAT',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ),
              SliverList.builder(
                itemCount: _results.length,
                itemBuilder: (context, index) {
                  final profile = _results[index];
                  final isFollowing = followedUids.contains(profile.linkedUid);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor:
                                const Color(0xFF7306DC).withValues(alpha: 0.35),
                            child: Text(
                              profile.name.isNotEmpty
                                  ? profile.name[0].toUpperCase()
                                  : '?',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  profile.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (profile.username.isNotEmpty)
                                  Text(
                                    '@${profile.username}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      color: Colors.white54,
                                      fontSize: 11,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          TactileScale(
                            pressedScale: 0.94,
                            onTap: isFollowing ? null : () => _follow(profile),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: isFollowing
                                    ? Colors.white.withValues(alpha: 0.12)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(100),
                              ),
                              child: Text(
                                isFollowing ? 'Following' : 'Follow',
                                style: GoogleFonts.inter(
                                  color: isFollowing
                                      ? Colors.white70
                                      : Colors.black,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
            if (friends.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Text(
                    'FOLLOWING & SAVED',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ),
              SliverList.builder(
                itemCount: friends.length,
                itemBuilder: (context, index) {
                  final f = friends[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.03),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            f.isAppUser
                                ? Icons.verified_user_outlined
                                : Icons.person_outline_rounded,
                            color: f.isAppUser
                                ? const Color(0xFF00FF66)
                                : Colors.white54,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (f.isAppUser && f.username.isNotEmpty)
                                  Text(
                                    '@${f.username}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      color: Colors.white38,
                                      fontSize: 11,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          TactileScale(
                            pressedScale: 0.88,
                            onTap: () => _confirmRemoveFriend(
                              context,
                              context.read<AppProvider>(),
                              f,
                              isLegacyOnly: !savedIds.contains(f.id),
                            ),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF2E43)
                                    .withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFFF2E43),
                                size: 17,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
