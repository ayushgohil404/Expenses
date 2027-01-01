import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../models/app_user.dart';
import '../../theme/app_theme.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';

/// Bottom sheet for adding a person to a Split expense.
/// Supports local autocomplete over existing friends plus rate-limited exact
/// email OR `@username` lookup for adding new friends securely.
class FriendPickerSheet extends StatefulWidget {
  final AppUser currentUser;
  final List<AppUser> friends;
  final List<AppUser> alreadySelected;
  final Future<AppUser?> Function(String exactEmailOrHandle)? onFindByEmail;

  const FriendPickerSheet({
    super.key,
    required this.currentUser,
    required this.friends,
    this.alreadySelected = const [],
    this.onFindByEmail,
  });

  static Future<AppUser?> show(
    BuildContext context, {
    required AppUser currentUser,
    required List<AppUser> friends,
    List<AppUser> alreadySelected = const [],
    Future<AppUser?> Function(String exactEmailOrHandle)? onFindByEmail,
  }) {
    return showModalBottomSheet<AppUser>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => FriendPickerSheet(
        currentUser: currentUser,
        friends: friends,
        alreadySelected: alreadySelected,
        onFindByEmail: onFindByEmail,
      ),
    );
  }

  @override
  State<FriendPickerSheet> createState() => _FriendPickerSheetState();
}

class _FriendPickerSheetState extends State<FriendPickerSheet> {
  final _searchController = TextEditingController();

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final RegExp _usernamePattern = RegExp(r'^@[a-z0-9_]{3,20}$');

  bool _isSearching = false;
  AppUser? _foundStranger;
  String? _errorMessage;
  bool _notRegisteredError = false;

  String get _query => _searchController.text.trim().toLowerCase();

  bool get _looksLikeCompleteEmail => _emailPattern.hasMatch(_query);
  bool get _looksLikeExactHandle => _usernamePattern.hasMatch(_query);
  bool get _canRunRemoteLookup =>
      _looksLikeCompleteEmail || _looksLikeExactHandle;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _searchRemoteUser() async {
    final query = _query;
    if (!_canRunRemoteLookup) {
      setState(() {
        _errorMessage =
            'Enter a complete email address or exact @username to find someone new.';
        _notRegisteredError = false;
        _foundStranger = null;
      });
      return;
    }

    if (query == widget.currentUser.email.toLowerCase() ||
        (widget.currentUser.hasUsername &&
            query == '@${widget.currentUser.username}')) {
      setState(() {
        _errorMessage = 'You are already included in this split.';
        _notRegisteredError = false;
        _foundStranger = null;
      });
      return;
    }

    for (final selected in widget.alreadySelected) {
      final matchesEmail = selected.email.toLowerCase() == query;
      final matchesHandle =
          selected.hasUsername && '@${selected.username}' == query;
      if (matchesEmail || matchesHandle) {
        setState(() {
          _errorMessage = 'This person is already added to the split.';
          _notRegisteredError = false;
          _foundStranger = null;
        });
        return;
      }
    }

    for (final friend in widget.friends) {
      final matchesEmail = friend.email.toLowerCase() == query;
      final matchesHandle =
          friend.hasUsername && '@${friend.username}' == query;
      if (matchesEmail || matchesHandle) {
        Navigator.pop(context, friend);
        return;
      }
    }

    if (widget.onFindByEmail == null) {
      setState(() {
        _errorMessage = 'Remote friend lookup is unavailable right now.';
        _notRegisteredError = false;
        _foundStranger = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _isSearching = true;
      _errorMessage = null;
      _notRegisteredError = false;
      _foundStranger = null;
    });

    try {
      final result = await widget.onFindByEmail!(query);
      if (!mounted) return;

      if (result == null) {
        setState(() {
          _errorMessage =
              'No user found for "$query". Ask them to sign in once first.';
          _notRegisteredError = true;
        });
        return;
      }

      final excludedUids = {
        widget.currentUser.uid,
        ...widget.alreadySelected.map((u) => u.uid),
      };
      if (excludedUids.contains(result.uid)) {
        setState(() {
          _errorMessage = 'This person is already included in the split.';
        });
        return;
      }

      setState(() => _foundStranger = result);
    } catch (error) {
      if (!mounted) return;
      final msg =
          error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
      setState(() {
        _errorMessage = msg.isNotEmpty
            ? msg
            : 'Could not search right now. Check your connection.';
      });
    } finally {
      if (mounted) {
        setState(() => _isSearching = false);
      }
    }
  }

  Future<void> _copyInviteMessage() async {
    final handle = widget.currentUser.handleLabel;
    await Clipboard.setData(
      ClipboardData(
        text:
            'Join me on Monetra at https://montera-sand.vercel.app. '
            'After signing in, share your @username with me or add $handle to a split.',
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Invite message copied to clipboard')),
    );
  }

  String _initialFor(AppUser user) {
    final trimmed = user.displayName.trim();
    if (trimmed.isNotEmpty) return trimmed[0].toUpperCase();
    if (user.email.isNotEmpty) return user.email[0].toUpperCase();
    return '?';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTheme.tokensOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;

    final excludedUids = <String>{
      widget.currentUser.uid,
      ...widget.alreadySelected.map((u) => u.uid),
    };

    final filteredFriends = widget.friends
        .where((friend) => !excludedUids.contains(friend.uid))
        .where((friend) => friend.matchesFriendSearch(_query))
        .toList();

    final matchesVisibleFriend = filteredFriends.any(
      (f) =>
          f.email.toLowerCase() == _query ||
          (f.hasUsername && '@${f.username}' == _query),
    );
    final showRemoteSearchButton = _canRunRemoteLookup && !matchesVisibleFriend;

    final availableHeight = math.max(
      220.0,
      (MediaQuery.of(context).size.height - keyboardHeight) * 0.80,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + keyboardHeight),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: availableHeight),
        child: CustomScrollView(
          shrinkWrap: true,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const BunnyMascotStage(
                        pose: BunnyMascotPose.handleBadge,
                        size: 54,
                        circular: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                'Add friend to split',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.35,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Search by @username or exact email.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  TextField(
                    controller: _searchController,
                    enabled: !_isSearching,
                    autocorrect: false,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) {
                      if (_canRunRemoteLookup) {
                        unawaited(_searchRemoteUser());
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Friend @username or exact email',
                      hintText: '@rahul or friend@gmail.com',
                      prefixIcon:
                          Icon(Icons.search_rounded, color: tokens.cobalt),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              tooltip: 'Clear search',
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _foundStranger = null;
                                  _errorMessage = null;
                                  _notRegisteredError = false;
                                });
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) {
                      setState(() {
                        _foundStranger = null;
                        _errorMessage = null;
                        _notRegisteredError = false;
                      });
                    },
                  ),
                  const SizedBox(height: 12),

                  if (_query.isEmpty || RegExp(r'^\+?[\d ()-]{7,}$').hasMatch(_query))
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _copyInviteMessage,
                        icon: const Icon(Icons.content_copy_outlined),
                        label: const Text('Copy invite to send by text'),
                      ),
                    ),
                  SafeAnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: MotionSprings.easeOutExpo,
                    alignment: Alignment.topCenter,
                    child: showRemoteSearchButton
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: SpringTapScale(
                              springWhenNoCallback: true,
                              enabled: !_isSearching,
                              child: FilledButton.icon(
                                onPressed:
                                    _isSearching ? null : _searchRemoteUser,
                                icon: _isSearching
                                    ? const ExcludeSemantics(
                                        child: SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      )
                                    : const Icon(Icons.person_search_rounded),
                                label: Text(
                                  _isSearching
                                      ? 'Searching...'
                                      : 'Find "$_query"',
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),

                  SafeAnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: MotionSprings.easeOutExpo,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      child: _errorMessage == null
                          ? const SizedBox.shrink()
                          : Padding(
                              key: ValueKey(
                                'err_${_errorMessage}_$_notRegisteredError',
                              ),
                              padding: const EdgeInsets.only(bottom: 12),
                              child: AccessibleErrorBanner(
                                message: _errorMessage!,
                                actionLabel:
                                    _notRegisteredError ? 'Copy Invite' : null,
                                onAction: _notRegisteredError
                                    ? _copyInviteMessage
                                    : null,
                              ),
                            ),
                    ),
                  ),

                  SafeAnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: MotionSprings.easeOutExpo,
                    alignment: Alignment.topCenter,
                    child: _foundStranger == null
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Semantics(
                              container: true,
                              liveRegion: true,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Found Account',
                                    style:
                                        theme.textTheme.labelMedium?.copyWith(
                                      color: tokens.cobalt,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  _FriendRow(
                                    user: _foundStranger!,
                                    initial: _initialFor(_foundStranger!),
                                    highlighted: true,
                                    trailingIcon:
                                        Icons.person_add_alt_1_rounded,
                                    onTap: () =>
                                        Navigator.pop(context, _foundStranger),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Saving this split will automatically add them to your friends.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),

                  Semantics(
                    header: true,
                    child: Text(
                      _query.isEmpty ? 'Your friends' : 'Matching friends',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),

            if (filteredFriends.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    _query.isEmpty
                        ? 'No other friends yet. Type someone\'s @username or exact email above to add them.'
                        : 'No matching friends found. Enter a complete email or exact @username to search.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              )
            else
              SliverList.separated(
                itemCount: filteredFriends.length,
                separatorBuilder: (_, _) => Divider(
                  color: tokens.hairline,
                  height: 1,
                ),
                itemBuilder: (context, index) {
                  final friend = filteredFriends[index];
                  return _FriendRow(
                    user: friend,
                    initial: _initialFor(friend),
                    highlighted: false,
                    trailingIcon: Icons.add_circle_outline_rounded,
                    onTap: () => Navigator.pop(context, friend),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _FriendRow extends StatelessWidget {
  final AppUser user;
  final String initial;
  final bool highlighted;
  final IconData trailingIcon;
  final VoidCallback onTap;

  const _FriendRow({
    required this.user,
    required this.initial,
    required this.highlighted,
    required this.trailingIcon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokensOf(context);
    final subtitle = user.email.isNotEmpty
        ? '${user.handleLabel} • ${user.email}'
        : user.handleLabel;

    return SpringTapScale(
      pressedScale: 0.985,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: highlighted ? tokens.cobaltTint : tokens.surface,
          borderRadius: highlighted ? BorderRadius.circular(16) : null,
          border: highlighted
              ? Border.all(color: tokens.cobalt.withValues(alpha: 0.4))
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: highlighted ? tokens.cobalt : tokens.obsidian,
                borderRadius: BorderRadius.circular(13),
              ),
              alignment: Alignment.center,
              child: ExcludeSemantics(
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              trailingIcon,
              color: highlighted ? tokens.cobalt : tokens.textSecondary,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }
}
