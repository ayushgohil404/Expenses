import '../../services/launch_config.dart';
import '../auth/email_sign_in_sheet.dart';
import '../../services/auth_service.dart' show AuthCancelledException;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/app_user.dart';
import '../../services/rate_limit_service.dart';
import '../../services/voice_assistant_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/money_utils.dart';
import '../../widgets/accessible_banners.dart';
import '../../widgets/monetra_kit.dart';
import '../../widgets/motion_primitives.dart';
import '../../widgets/simple_markdown_view.dart';
import '../../services/device_access.dart';

/// Unified Profile, Theme, Daily Reminders, AI Quotas, Legal Docs, Data Export, and Account Management screen.
class SettingsScreen extends StatefulWidget {
  final Future<void> Function(String, String)? onSetPassword;
  final AppUser currentUser;
  final ThemeMode currentThemeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<AppCurrency>? onCurrencyChanged;
  final VoidCallback? onReplayFeatureTour;
  final bool reminderEnabled;
  final TimeOfDay reminderTime;
  final Future<void> Function(bool enabled, TimeOfDay time) onReminderChanged;
  final Future<void> Function(String displayName, String? upiId)
  onUpdateProfile;
  final Future<List<RateLimitStatus>> Function() onLoadRateLimits;
  final Future<String> Function() onExportData;
  final Future<void> Function() onDeleteAccount;
  final Future<void> Function() onReplayOnboarding;
  final VoidCallback onOpenProPlan;
  final Future<void> Function() onSignOut;
  final VoiceAssistantService? voiceService;
  final VoidCallback? onImportExpenses;
  final VoidCallback? onSharingControls;
  final VoidCallback? onOpenWeeklyWrapped;

  const SettingsScreen({
    super.key,
    this.onSetPassword,
    required this.currentUser,
    required this.currentThemeMode,
    required this.onThemeModeChanged,
    this.onCurrencyChanged,
    this.onReplayFeatureTour,
    required this.reminderEnabled,
    required this.reminderTime,
    required this.onReminderChanged,
    required this.onUpdateProfile,
    required this.onLoadRateLimits,
    required this.onExportData,
    required this.onDeleteAccount,
    required this.onReplayOnboarding,
    required this.onOpenProPlan,
    required this.onSignOut,
    this.voiceService,
    this.onImportExpenses,
    this.onSharingControls,
    this.onOpenWeeklyWrapped,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  bool _savingReminder = false;
  ({bool microphone, bool notifications})? _access;
  int _refreshId = 0;

  late final TextEditingController _nameController;
  late bool _reminderEnabled;
  late TimeOfDay _reminderTime;

  List<RateLimitStatus>? _rateLimits;
  bool _savingProfile = false;
  bool _deletingAccount = false;
  String? _statusMessage;
  bool _statusIsError = false;
  late ThemeMode _selectedTheme;

  @override
  void didUpdateWidget(SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentThemeMode != oldWidget.currentThemeMode) {
      _selectedTheme = widget.currentThemeMode;
    }
  }

  static const Color _obsidianGround = Color(0xFF0D0E12);
  static const Color _cobaltBrand = Color(0xFF2563EB);

  @override
  void initState() {
    super.initState();
    _selectedTheme = widget.currentThemeMode;
    _nameController = TextEditingController(
      text: widget.currentUser.displayName,
    );
    if (DeviceAccess.isAndroid) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(_refreshAccess());
    }
    _reminderEnabled = widget.reminderEnabled;
    _reminderTime = widget.reminderTime;
    unawaited(_loadRateLimits());
  }

  @override
  void dispose() {
    _nameController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshAccess());
  }

  Future<void> _refreshAccess() async {
    final id = ++_refreshId;
    final access = await DeviceAccess.read();
    if (mounted && _refreshId == id && access != _access) {
      setState(() => _access = access);
    }
  }

  Future<void> _openAccess(bool notifications) async {
    final opened = await DeviceAccess.openSettings(
      notifications: notifications,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Open Android Settings → Apps → Monetra to manage access.',
          ),
        ),
      );
    }
  }

  Future<void> _updateReminder(bool enabled, TimeOfDay time) async {
    if (_savingReminder) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _savingReminder = true);
    try {
      await widget.onReminderChanged(enabled, time);
      if (!mounted) return;
      setState(() {
        _reminderEnabled = enabled;
        _reminderTime = time;
      });
    } catch (_) {
      await _refreshAccess();
      if (!mounted) return;
      final denied = enabled && _access?.notifications == false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            denied
                ? 'Notifications are off. Allow daily reminders in Android settings.'
                : 'Could not update the reminder. Check notification access and try again.',
          ),
          action: denied
              ? SnackBarAction(
                  label: 'Settings',
                  onPressed: () => unawaited(_openAccess(true)),
                )
              : null,
        ),
      );
      return;
    } finally {
      if (mounted) setState(() => _savingReminder = false);
    }
    if (mounted) await _refreshAccess();
  }

  Future<void> _loadRateLimits() async {
    try {
      final list = await widget.onLoadRateLimits();
      if (mounted) {
        setState(
          () => _rateLimits = list
              .where(
                (item) =>
                    item.action != RateLimitedAction.upiOrderCreate &&
                    item.action != RateLimitedAction.upiUtrSubmit,
              )
              .toList(),
        );
      }
    } catch (_) {}
  }

  Future<void> _saveProfile() async {
    if (_savingProfile) return;
    FocusScope.of(context).unfocus();
    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _savingProfile = true;
      _statusMessage = null;
    });
    try {
      await widget.onUpdateProfile(
        _nameController.text,
        widget.currentUser.upiId,
      );
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Profile updated.';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e
            .toString()
            .replaceFirst(RegExp(r'^Exception:\s*'), '')
            .trim();
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _pickReminderTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _reminderTime,
    );
    if (picked == null || !mounted) return;
    await _updateReminder(_reminderEnabled, picked);
  }

  Future<void> _exportData() async {
    unawaited(HapticFeedback.selectionClick());
    try {
      final jsonText = await widget.onExportData();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Exported Ledger JSON'),
          content: SizedBox(
            width: double.maxFinite,
            height: 280,
            child: SingleChildScrollView(
              child: SelectableText(
                jsonText,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                unawaited(Clipboard.setData(ClipboardData(text: jsonText)));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('JSON copied to clipboard')),
                );
              },
              child: const Text('Copy All'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account Permanently?'),
        content: const Text(
          'This removes your profile, @username lock, and solo expenses permanently. Shared splits remain visible to peers.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: const Text('Delete Account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingAccount = true);
    try {
      await widget.onDeleteAccount();
      if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
    } on AuthCancelledException {
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e
            .toString()
            .replaceFirst(RegExp(r'^Exception:\s*'), '')
            .trim();
        _statusIsError = true;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_statusMessage!)));
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You can sign back in anytime with Google.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await widget.onSignOut();
    }
  }

  void _openDoc(String title, String assetPath) {
    unawaited(
      Navigator.push(
        context,
        SmoothPageRoute(
          builder: (_) =>
              SimpleMarkdownAssetScreen(title: title, assetPath: assetPath),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTheme.tokensOf(context);
    final isDark = theme.brightness == Brightness.dark;
    final isPro = widget.currentUser.isProActive;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(title: const Text('Account & Settings')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                StaggeredSlideFade(
                  index: 0,
                  child: _buildProfileHero(
                    context: context,
                    theme: theme,
                    tokens: tokens,
                    isDark: isDark,
                    isPro: isPro,
                  ),
                ),
                const SizedBox(height: 12),

                if (paidPlansEnabled)
                  StaggeredSlideFade(
                    index: 1,
                    child: MonetraProSpotlightRow(
                      title: isPro ? 'Pro VIP Active' : 'Upgrade to Pro',
                      subtitle: isPro
                          ? (widget.currentUser.planExpiresAt == null
                                ? 'Lifetime VIP • Manage plan & history'
                                : 'Active until ${_formatDate(widget.currentUser.planExpiresAt!)}')
                          : '100/day AI entries, Coach & itemized splits',
                      badgeText: 'PRO',
                      isProActive: isPro,
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        widget.onOpenProPlan();
                      },
                    ),
                  ),
                const SizedBox(height: 18),

                // Appearance & Daily Reminder
                _sectionHeader(
                  context,
                  DeviceAccess.supportsReminders
                      ? 'Appearance & Daily Reminder'
                      : 'Appearance',
                ),
                const SizedBox(height: 8),
                StaggeredSlideFade(
                  index: 2,
                  child: _buildAppearanceSection(
                    context: context,
                    theme: theme,
                    tokens: tokens,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(height: 18),

                if (DeviceAccess.isAndroid) ...[
                  _sectionHeader(context, 'App permissions'),
                  const SizedBox(height: 8),
                  _buildPermissions(tokens),
                  const SizedBox(height: 18),
                ],

                // AI & Upload Quotas with contextual Free -> Pro pill
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _sectionHeader(context, 'AI & Upload Quotas'),
                    if (paidPlansEnabled && !isPro)
                      Material(
                        color: _cobaltBrand,
                        borderRadius: BorderRadius.circular(999),
                        clipBehavior: Clip.antiAlias,
                        child: Semantics(
                          button: true,
                          label: 'Upgrade to Pro for higher daily limits',
                          child: InkWell(
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              widget.onOpenProPlan();
                            },
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.workspace_premium_rounded,
                                    size: 15,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 5),
                                  const Flexible(
                                    child: Text(
                                      'Upgrade to Pro',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                StaggeredSlideFade(
                  index: 3,
                  child: _buildQuotasSection(
                    context: context,
                    theme: theme,
                    tokens: tokens,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(height: 18),

                // Recaps & receipts & Share-to-Track
                _sectionHeader(context, 'Recaps & receipts'),
                const SizedBox(height: 8),
                StaggeredSlideFade(index: 5, child: _buildToolsSection(tokens)),
                const SizedBox(height: 18),

                // Guide & Legal Docs
                _sectionHeader(context, 'Legal & Help'),
                const SizedBox(height: 8),
                StaggeredSlideFade(
                  index: 6,
                  child: _buildLegalAndGuideSection(
                    context: context,
                    tokens: tokens,
                  ),
                ),
                const SizedBox(height: 18),

                // Account Actions
                _sectionHeader(context, 'Account Actions'),
                const SizedBox(height: 8),
                StaggeredSlideFade(
                  index: 7,
                  child: _buildAccountActionsSection(
                    context: context,
                    theme: theme,
                    tokens: tokens,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    final tokens = AppTheme.tokensOf(context);
    return Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: tokens.textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.35,
        ),
      ),
    );
  }

  Widget _buildProfileHero({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isDark,
    required bool isPro,
  }) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final tierBadgeBg = isPro ? tokens.positiveBg : tokens.surfaceSubtle;
    final tierBadgeFg = isPro
        ? AppTheme.positiveColor(theme)
        : tokens.textSecondary;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Semantics(
                button: widget.voiceService != null,
                excludeSemantics: widget.voiceService != null,
                label: widget.voiceService != null
                    ? 'Bunny mascot. Tap to hear your username.'
                    : null,
                child: BunnyMascotStage(
                  pose: BunnyMascotPose.handleBadge,
                  size: 76,
                  borderRadius: BorderRadius.circular(20),
                  onTap: widget.voiceService == null
                      ? null
                      : () => unawaited(
                          widget.voiceService!.speak(
                            'Your Monetra handle is ${widget.currentUser.handleLabel}. Friends can use it to find you for shared bills.',
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          widget.currentUser.handleLabel,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: tierBadgeBg,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isPro
                                  ? tierBadgeFg.withValues(alpha: 0.35)
                                  : tokens.hairline,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isPro) ...[
                                PulseGlowDot(size: 6.5, color: tierBadgeFg),
                                const SizedBox(width: 4),
                              ],
                              Text(
                                isPro ? 'PRO VIP' : 'FREE',
                                style: TextStyle(
                                  color: tierBadgeFg,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.currentUser.email,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Divider(height: 1, color: tokens.hairline),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'Display Name'),
          ),
          SafeAnimatedSize(
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _statusMessage == null
                  ? const SizedBox.shrink()
                  : Padding(
                      key: ValueKey('${_statusIsError}_$_statusMessage'),
                      padding: const EdgeInsets.only(top: 12),
                      child: _statusIsError
                          ? AccessibleErrorBanner(message: _statusMessage!)
                          : AccessibleStatusBanner(
                              message: _statusMessage!,
                              isSuccess: true,
                            ),
                    ),
            ),
          ),
          const SizedBox(height: 14),
          SpringTapScale(
            springWhenNoCallback: true,
            enabled: !_savingProfile,
            child: FilledButton(
              onPressed: _savingProfile ? null : _saveProfile,
              style: FilledButton.styleFrom(
                backgroundColor: isDark ? Colors.white : _obsidianGround,
                foregroundColor: isDark ? _obsidianGround : Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              child: Text(_savingProfile ? 'Saving...' : 'Save Profile'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openCurrencyPicker() async {
    final tokens = AppTheme.tokensOf(context);
    final picked = await showModalBottomSheet<AppCurrency>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final current = MoneyUtils.activeCurrency.value;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  'Choose Display Currency',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                  itemCount: AppCurrency.catalog.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: tokens.hairline),
                  itemBuilder: (_, index) {
                    final item = AppCurrency.catalog[index];
                    final selected = item.code == current.code;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      selected: selected,
                      selectedTileColor: tokens.cobaltTint.withValues(
                        alpha: 0.35,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: selected
                            ? tokens.cobalt
                            : tokens.surfaceSubtle,
                        foregroundColor: selected
                            ? Colors.white
                            : tokens.textPrimary,
                        child: Text(
                          item.symbol.trim(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      title: Text(
                        '${item.name} (${item.code})',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      subtitle: Text(
                        item.decimalDigits == 0
                            ? 'Whole units · Global grouping'
                            : (item.indianGrouping
                                  ? '2 decimals · 1,00,000 grouping'
                                  : '2 decimals · 1,000,000 grouping'),
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                      trailing: selected
                          ? Icon(
                              Icons.check_circle_rounded,
                              color: tokens.cobalt,
                            )
                          : null,
                      onTap: () => Navigator.pop(ctx, item),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (picked == null) return;
    unawaited(HapticFeedback.selectionClick());
    MoneyUtils.setCurrencyByCode(picked.code);
    widget.onCurrencyChanged?.call(picked);
  }

  Widget _buildAppearanceSection({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isDark,
  }) {
    const modeOptions = <({ThemeMode mode, String label, IconData icon})>[
      (
        mode: ThemeMode.system,
        label: 'System',
        icon: Icons.brightness_auto_rounded,
      ),
      (mode: ThemeMode.light, label: 'Light', icon: Icons.light_mode_outlined),
      (mode: ThemeMode.dark, label: 'Dark', icon: Icons.dark_mode_outlined),
    ];

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final scaledFont = MediaQuery.textScalerOf(context).scale(13);
    final compactIcons = scaledFont > 19;

    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tokens.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Theme Mode',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 10),
                Material(
                  color: tokens.surfaceSubtle,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                    side: BorderSide(color: tokens.hairline),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      children: modeOptions.map((opt) {
                        final selected = opt.mode == _selectedTheme;
                        return Expanded(
                          child: Semantics(
                            button: true,
                            selected: selected,
                            label: '${opt.label} theme',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () {
                                if (!selected) {
                                  unawaited(HapticFeedback.selectionClick());
                                  setState(() => _selectedTheme = opt.mode);
                                  widget.onThemeModeChanged(opt.mode);
                                }
                              },
                              child: AnimatedContainer(
                                duration: disableAnimations
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                                curve: MotionSprings.easeOutExpo,
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? (isDark
                                            ? tokens.obsidianPill
                                            : tokens.surface)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(999),
                                  border: selected
                                      ? Border.all(color: tokens.hairline)
                                      : null,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (!compactIcons) ...[
                                      ExcludeSemantics(
                                        child: Icon(
                                          opt.icon,
                                          size: 16,
                                          color: selected
                                              ? (isDark
                                                    ? tokens.cobaltLight
                                                    : _cobaltBrand)
                                              : tokens.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Flexible(
                                      child: Text(
                                        opt.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: selected
                                              ? tokens.textPrimary
                                              : tokens.textSecondary,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.hairline),
          ValueListenableBuilder<AppCurrency>(
            valueListenable: MoneyUtils.activeCurrency,
            builder: (ctx, active, _) => ListTile(
              leading: Icon(
                Icons.public_rounded,
                color: isDark ? tokens.cobaltLight : _cobaltBrand,
              ),
              title: const Text(
                'Display Currency',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
              ),
              subtitle: Text('${active.name} (${active.code})'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.cobaltTint,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${active.code} · ${active.symbol.trim()}',
                      style: AppTheme.tabular(
                        TextStyle(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: tokens.textSecondary,
                  ),
                ],
              ),
              onTap: _openCurrencyPicker,
            ),
          ),
          if (DeviceAccess.supportsReminders) ...[
            Divider(height: 1, color: tokens.hairline),
            ListTile(
              onTap: _savingReminder
                  ? null
                  : () => _updateReminder(!_reminderEnabled, _reminderTime),
              title: const Text(
                'Daily Expense Reminder',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
              ),
              subtitle: Text(
                _savingReminder
                    ? 'Updating reminder…'
                    : _reminderEnabled
                    ? _access?.notifications == false
                          ? 'Paused by Android. Review App permissions below.'
                          : 'Scheduled at ${_reminderTime.format(context)}'
                    : 'Off · Turn on notifications to log expenses daily.',
              ),
              trailing: MonetraSquashSwitch(
                value: _reminderEnabled,
                semanticsLabel: 'Toggle Daily Expense Reminder',
                onChanged: (val) => _updateReminder(val, _reminderTime),
              ),
            ),
          ],
          if (_reminderEnabled && DeviceAccess.supportsReminders) ...[
            Divider(height: 1, color: tokens.hairline),
            ListTile(
              leading: Icon(
                Icons.access_time_rounded,
                color: isDark ? tokens.cobaltLight : _cobaltBrand,
              ),
              title: const Text(
                'Reminder Time',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.cobaltTint,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _reminderTime.format(context),
                      style: AppTheme.tabular(
                        TextStyle(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: tokens.textSecondary,
                  ),
                ],
              ),
              onTap: _savingReminder ? null : _pickReminderTime,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPermissions(MonetraColors tokens) {
    String status(bool? enabled) => switch (enabled) {
      true => 'Allowed',
      false => 'Off',
      null => 'Check Android settings',
    };
    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tokens.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _navRow(
            icon: Icons.mic_none_rounded,
            title: 'Microphone',
            subtitle:
                '${status(_access?.microphone)} · Optional for dictation. You can always type instead.',
            onTap: () => _openAccess(false),
            tokens: tokens,
            isFirst: true,
          ),
          Divider(height: 1, color: tokens.hairline),
          _navRow(
            icon: Icons.notifications_outlined,
            title: 'Notifications',
            subtitle:
                '${status(_access?.notifications)} · Used for daily reminders.',
            onTap: () => _openAccess(true),
            tokens: tokens,
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _buildQuotasSection({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
    required bool isDark,
  }) {
    final cobaltInk = isDark ? tokens.cobaltLight : _cobaltBrand;

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairline),
      ),
      padding: const EdgeInsets.all(16),
      child: _rateLimits == null
          ? const Column(
              children: [
                ShimmerBox(height: 28),
                SizedBox(height: 12),
                ShimmerBox(height: 28),
                SizedBox(height: 12),
                ShimmerBox(height: 28),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...List.generate(_rateLimits!.length, (i) {
                  final item = _rateLimits![i];
                  final ratio = item.dailyLimit > 0
                      ? (item.usedToday / item.dailyLimit).clamp(0.0, 1.0)
                      : 0.0;
                  final nearCap = ratio >= 0.85;
                  final barColor = nearCap
                      ? AppTheme.negativeColor(theme)
                      : cobaltInk;

                  return Column(
                    children: [
                      if (i > 0) ...[
                        const SizedBox(height: 12),
                        Divider(height: 1, color: tokens.hairline),
                        const SizedBox(height: 12),
                      ],
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              item.action.shortTitle,
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${item.usedToday} / ${item.dailyLimit}',
                            style: AppTheme.tabular(
                              TextStyle(
                                color: nearCap
                                    ? AppTheme.negativeColor(theme)
                                    : tokens.textSecondary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 6,
                          backgroundColor: tokens.surfaceSubtle,
                          valueColor: AlwaysStoppedAnimation<Color>(barColor),
                        ),
                      ),
                    ],
                  );
                }),
              ],
            ),
    );
  }

  Future<void> _showReceiptPreferences() async {
    final key = 'receipt_ai_consent_v2_${widget.currentUser.uid}';
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final allowed = prefs.getBool(key) ?? false;
    final reset = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Share to Track'),
        content: SingleChildScrollView(
          child: Text(
            'On Android, share a payment receipt or screenshot to Monetra. Review the details and confirm to save.\n\n'
            'Common UPI messages are read on this device. '
            '${allowed ? "When needed, Monetra sends receipt text or images to Groq or Google Gemini via Vercel." : "You’ll be asked before AI reads your receipt."}',
          ),
        ),
        actions: [
          if (allowed)
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Ask before AI scans'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    if (reset == true) await prefs.remove(key);
  }

  Widget _buildToolsSection(MonetraColors tokens) {
    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tokens.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (widget.onOpenWeeklyWrapped != null) ...[
            _navRow(
              icon: Icons.auto_stories_rounded,
              title: 'Weekly Wrapped',
              subtitle: '7-day spending recap',
              onTap: widget.onOpenWeeklyWrapped,
              tokens: tokens,
              isFirst: true,
            ),
            Divider(height: 1, color: tokens.hairline),
          ],
          _navRow(
            icon: Icons.ios_share_rounded,
            title: 'Share to Track',
            subtitle: 'Android receipt sharing and AI scan preferences',
            onTap: _showReceiptPreferences,
            tokens: tokens,
            isFirst: widget.onOpenWeeklyWrapped == null,
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _buildLegalAndGuideSection({
    required BuildContext context,
    required MonetraColors tokens,
  }) {
    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tokens.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (widget.onReplayFeatureTour != null) ...[
            _navRow(
              icon: Icons.explore_outlined,
              title: 'Interactive Button Tour',
              subtitle: 'Step-by-step highlight of every dashboard control',
              onTap: () {
                Navigator.pop(context);
                widget.onReplayFeatureTour!();
              },
              tokens: tokens,
              isFirst: true,
            ),
            Divider(height: 1, color: tokens.hairline),
          ],
          _navRow(
            icon: Icons.play_circle_outline_rounded,
            title: 'Replay Startup Guide',
            subtitle: 'Voice-guided Bunny walkthrough',
            onTap: () async {
              Navigator.pop(context);
              await widget.onReplayOnboarding();
            },
            tokens: tokens,
            isFirst: widget.onReplayFeatureTour == null,
          ),
          Divider(height: 1, color: tokens.hairline),
          _navRow(
            icon: Icons.menu_book_outlined,
            title: 'User Guide',
            onTap: () => _openDoc('User Guide', 'docs/USER_GUIDE.md'),
            tokens: tokens,
          ),
          Divider(height: 1, color: tokens.hairline),
          _navRow(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy Policy',
            onTap: () => _openDoc('Privacy Policy', 'docs/PRIVACY_POLICY.md'),
            tokens: tokens,
          ),
          Divider(height: 1, color: tokens.hairline),
          _navRow(
            icon: Icons.gavel_outlined,
            title: 'Terms & Conditions',
            onTap: () =>
                _openDoc('Terms & Conditions', 'docs/TERMS_AND_CONDITIONS.md'),
            tokens: tokens,
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _buildAccountActionsSection({
    required BuildContext context,
    required ThemeData theme,
    required MonetraColors tokens,
  }) {
    final dangerColor = AppTheme.negativeColor(theme);

    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tokens.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _navRow(
            icon: Icons.download_outlined,
            title: 'Export Data (JSON)',
            onTap: _exportData,
            tokens: tokens,
            isFirst: true,
          ),
          Divider(height: 1, color: tokens.hairline),
          if (widget.onImportExpenses != null) ...[
            _navRow(
              icon: Icons.file_upload_outlined,
              title: 'Import expenses',
              subtitle: 'CSV or Monetra backup',
              onTap: widget.onImportExpenses,
              tokens: tokens,
            ),
            Divider(height: 1, color: tokens.hairline),
          ],
          if (widget.onSharingControls != null) ...[
            _navRow(
              icon: Icons.shield_outlined,
              title: 'Sharing controls',
              subtitle: 'Report a bill or block a person',
              onTap: widget.onSharingControls,
              tokens: tokens,
            ),
            Divider(height: 1, color: tokens.hairline),
          ],
          if (widget.onSetPassword != null) ...[
            _navRow(
              icon: Icons.password_rounded,
              title: 'Set a password',
              subtitle: 'Sign in with Google or email',
              tokens: tokens,
              onTap: () => Navigator.push(
                context,
                SmoothPageRoute(
                  builder: (_) => EmailSignInSheet(
                    accountEmail: widget.currentUser.email,
                    signIn: widget.onSetPassword!,
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: tokens.hairline),
          ],
          _navRow(
            icon: Icons.logout_rounded,
            title: 'Sign Out',
            onTap: _confirmSignOut,
            tokens: tokens,
          ),
          Divider(height: 1, color: tokens.hairline),
          _navRow(
            icon: Icons.delete_forever_outlined,
            title: _deletingAccount ? 'Deleting Account...' : 'Delete Account',
            titleColor: dangerColor,
            iconColor: dangerColor,
            trailing: const SizedBox.shrink(),
            onTap: _deletingAccount ? null : _confirmDeleteAccount,
            tokens: tokens,
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _navRow({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback? onTap,
    required MonetraColors tokens,
    Color? titleColor,
    Color? iconColor,
    Widget? trailing,
    bool isFirst = false,
    bool isLast = false,
  }) {
    return ListTile(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: isFirst ? const Radius.circular(20) : Radius.zero,
          bottom: isLast ? const Radius.circular(20) : Radius.zero,
        ),
      ),
      leading: Icon(icon, color: iconColor ?? tokens.textPrimary),
      title: Text(
        title,
        style: TextStyle(
          color: titleColor ?? tokens.textPrimary,
          fontWeight: FontWeight.w600,
          fontSize: 14.5,
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
            )
          : null,
      trailing:
          trailing ??
          Icon(Icons.chevron_right_rounded, color: tokens.textSecondary),
      onTap: onTap,
    );
  }

  String _formatDate(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }
}
