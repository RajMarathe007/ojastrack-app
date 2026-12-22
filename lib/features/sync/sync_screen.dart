import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../state/app_state.dart';
import '../profile/profile_inputs.dart' show PillChoice;
import 'sync_api.dart';
import 'sync_engine.dart';
import 'sync_service.dart';

/// The owner's server address, filled in on the sync screen until another is
/// typed. Paste your Render URL here (such as 'https://ojastrack.onrender.com')
/// so a new phone only needs the email and password.
const kDefaultSyncServer = '';

/// "today at 9:41 AM", "yesterday at 9:41 PM", "Tue 22 Dec at 8:05 AM".
String syncWhen(DateTime t, DateTime now) {
  final ago = now.difference(t);
  if (!ago.isNegative && ago.inSeconds < 60) return 'just now';
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  return switch (days) {
    0 => 'today at ${fmtTime(t)}',
    1 => 'yesterday at ${fmtTime(t)}',
    _ => '${fmtShortDate(t)} at ${fmtTime(t)}',
  };
}

/// Cloud sync: what it does, your server, your account and how the last sync
/// went. Optional; without it everything stays on this phone.
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  /// Opens the screen with the app's fade-and-rise page transition.
  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const SyncScreen(),
        transitionsBuilder: (_, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved),
              child: child,
            ),
          );
        },
      );

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  late final TextEditingController _server;
  late final TextEditingController _email;
  final _password = TextEditingController();
  late final SyncService _sync;
  bool _create = false;
  bool _showPassword = false;
  String? _formError;
  ServerCheck? _check;
  SyncStatus? _lastStatus;

  @override
  void initState() {
    super.initState();
    final raw = AppScope.read(context).settings.raw;
    _server = TextEditingController(text: raw[SyncKeys.server] ?? kDefaultSyncServer);
    _email = TextEditingController(text: raw[SyncKeys.email] ?? '');
    _sync = SyncScope.of(context)..addListener(_onSync);
    _lastStatus = _sync.status;
    if (_sync.signedIn) _sync.refreshAccount();
  }

  /// After a run, the server holds a new number of entries.
  void _onSync() {
    if (_lastStatus == SyncStatus.syncing && _sync.status == SyncStatus.idle) _sync.refreshAccount();
    _lastStatus = _sync.status;
  }

  @override
  void dispose() {
    _sync.removeListener(_onSync);
    _server.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _formReady => looksLikeEmail(_email.text) && _password.text.length >= 8 && _server.text.trim().isNotEmpty;

  Future<void> _checkServer() async {
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    final app = AppScope.read(context);
    setState(() => _check = null);
    final url = normalizeServerUrl(_server.text);
    if (url != null) {
      _server.text = url;
      await app.setSetting(SyncKeys.server, url);
    }
    final result = await _sync.checkServer(_server.text);
    if (mounted) setState(() => _check = result);
  }

  Future<void> _submit() async {
    HapticFeedback.mediumImpact();
    FocusScope.of(context).unfocus();
    setState(() => _formError = null);
    final args = (server: _server.text, email: _email.text, password: _password.text);
    final error = _create
        ? await _sync.register(server: args.server, email: args.email, password: args.password)
        : await _sync.signIn(server: args.server, email: args.email, password: args.password);
    if (!mounted) return;
    if (error != null) {
      setState(() => _formError = error);
      return;
    }
    // Offers to save the email and password in the phone's password
    // manager: a new phone needs them to reach the cloud copy.
    TextInput.finishAutofillContext();
    _password.clear();
    setState(() => _check = null);
    showKSnack(context, 'Signed in as ${_sync.email}', icon: Icons.cloud_done_rounded);
  }

  Future<void> _signOut() async {
    HapticFeedback.mediumImpact();
    final done = _sync.signOut();
    showKSnack(context, 'Signed out. Your entries stay on this phone.', icon: Icons.logout_rounded);
    await done;
  }

  Future<void> _delete() async {
    HapticFeedback.mediumImpact();
    final first = await _ask(
      context,
      title: 'Delete the cloud copy?',
      body: 'This deletes your account and every entry on your server. This phone keeps all its data.',
      action: 'Continue',
    );
    if (!first || !mounted) return;
    final sure = await _ask(
      context,
      title: 'Delete it for good?',
      body: 'The cloud copy can’t be brought back. You can make a new account and sync again later.',
      action: 'Delete',
      cancel: 'Keep it',
    );
    if (!sure || !mounted) return;
    final error = await _sync.deleteCloudCopy();
    if (!mounted) return;
    showKSnack(
      context,
      error ?? 'Cloud copy deleted',
      icon: error == null ? Icons.delete_outline_rounded : Icons.error_outline_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sync = SyncScope.watch(context);
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);

    final sections = <(String, Widget)>[
      (
        'header',
        Row(
          children: [
            Semantics(
              button: true,
              label: 'Back',
              child: GlassCard(
                radius: 22,
                padding: const EdgeInsets.all(11),
                onTap: () => Navigator.pop(context),
                child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 22),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text('Cloud sync', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
      ('status', _StatusCard(sync: sync)),
      ('about', const _About()),
      if (!sync.signedIn) ...[
        ('server', _serverSection(context, sync)),
        ('form', _formSection(context, sync)),
      ] else ...[
        ('account', _AccountSection(sync: sync)),
        ('actions', _actions(context, sync)),
        ('delete', _deleteSection(context, sync)),
      ],
      (
        'note',
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'Sync runs when you open the app, when you come back to it and shortly after you change something. '
            'Settings for app lock, backups and Samsung Health stay on each phone.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
        ),
      ),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
          children: [
            for (final (i, (key, w)) in sections.indexed)
              Padding(
                key: ValueKey(key),
                padding: const EdgeInsets.only(bottom: 16),
                child: StaggeredEntrance(index: i, child: w),
              ),
          ],
        ),
      ),
    );
  }

  Widget _serverSection(BuildContext context, SyncService sync) {
    final k = context.k;
    final check = _check;
    final (noteIcon, noteColor, note) = check == null
        ? (
            Icons.bedtime_rounded,
            k.inkMuted,
            'Free servers sleep when nobody uses them, so the first answer can take up to a minute.',
          )
        : (
            check.ok ? Icons.check_circle_rounded : Icons.info_rounded,
            check.ok ? KColors.success : (check == ServerCheck.asleep ? KColors.protein : KColors.danger),
            check.message,
          );
    return _Group('Your server', [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Row(
          children: [
            Expanded(
              child: _Field(
                controller: _server,
                hint: 'your-app.onrender.com',
                icon: Icons.dns_rounded,
                keyboard: TextInputType.url,
                onChanged: (_) => setState(() => _check = null),
                onSubmitted: (_) => _checkServer(),
              ),
            ),
            const SizedBox(width: 8),
            _Busy(
              busy: sync.checking,
              child: PillButton(
                label: sync.checking ? 'Checking' : 'Check',
                icon: Icons.wifi_tethering_rounded,
                color: KColors.focus,
                onTap: _checkServer,
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Row(
            key: ValueKey(note),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(noteIcon, size: 16, color: noteColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  note,
                  style: context.text.bodySmall?.copyWith(
                    color: check == null ? k.inkMuted : k.ink,
                    fontWeight: check?.ok == true ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _formSection(BuildContext context, SyncService sync) {
    final k = context.k;
    final label = sync.busy
        ? (_create ? 'Creating account' : 'Signing in')
        : (_create ? 'Create account' : 'Sign in');
    // One autofill group, so a password manager fills and saves the email
    // and password as a pair; saved only after a sign-in that worked.
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: _Group('Account', [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          child: PillChoice<bool>(
            options: const [false, true],
            selected: _create,
            label: (create) => create ? 'Create account' : 'Sign in',
            color: KColors.routine,
            onSelected: (create) => setState(() {
              _create = create;
              _formError = null;
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
          child: _Field(
            controller: _email,
            hint: 'Email',
            icon: Icons.alternate_email_rounded,
            keyboard: TextInputType.emailAddress,
            autofill: const [AutofillHints.email],
            onChanged: (_) => setState(() => _formError = null),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: _Field(
            controller: _password,
            hint: 'Password',
            icon: Icons.key_rounded,
            obscure: !_showPassword,
            autofill: [_create ? AutofillHints.newPassword : AutofillHints.password],
            onChanged: (_) => setState(() => _formError = null),
            onSubmitted: (_) => _formReady && !sync.busy ? _submit() : null,
            trailing: IconButton(
              tooltip: _showPassword ? 'Hide password' : 'Show password',
              onPressed: () => setState(() => _showPassword = !_showPassword),
              icon: Icon(
                _showPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                color: k.inkMuted,
                size: 20,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Text(
            _create
                ? 'At least 8 characters. Use one you don’t use anywhere else.'
                : 'The email and password of your account on this server.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          child: _formError == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.error_outline_rounded, size: 16, color: KColors.danger),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _formError!,
                          style: context.text.bodySmall?.copyWith(color: k.ink, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Align(
            alignment: Alignment.centerRight,
            child: _Busy(
              busy: sync.busy,
              enabled: _formReady,
              child: PillButton(
                label: label,
                icon: _create ? Icons.person_add_alt_1_rounded : Icons.login_rounded,
                color: KColors.routine,
                filled: true,
                onTap: _submit,
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _actions(BuildContext context, SyncService sync) {
    final syncing = sync.status == SyncStatus.syncing;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      alignment: WrapAlignment.end,
      children: [
        PillButton(
          label: 'Sign out',
          icon: Icons.logout_rounded,
          color: KColors.focus,
          onTap: _signOut,
        ),
        _Busy(
          busy: syncing,
          child: PillButton(
            label: syncing ? 'Syncing' : 'Sync now',
            icon: Icons.sync_rounded,
            color: KColors.routine,
            filled: true,
            onTap: () {
              HapticFeedback.mediumImpact();
              sync.syncNow();
            },
          ),
        ),
      ],
    );
  }

  Widget _deleteSection(BuildContext context, SyncService sync) => _Group(null, [
        InkWell(
          onTap: sync.busy ? null : _delete,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                const IconBubble(icon: Icons.delete_forever_rounded, color: KColors.danger, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Delete cloud copy', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        'Deletes your account and everything on the server. This phone keeps all its data.',
                        style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
                      ),
                    ],
                  ),
                ),
                sync.busy
                    ? const Padding(
                        padding: EdgeInsets.all(4),
                        child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: KColors.danger),
                        ),
                      )
                    : Icon(Icons.chevron_right_rounded, color: context.k.inkMuted),
              ],
            ),
          ),
        ),
      ]);
}

/// The state of sync at a glance, with what is happening right now.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.sync});

  final SyncService sync;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final now = ClockScope.of(context).now;
    final last = sync.lastOk;
    final progress = sync.progress;
    final (IconData icon, Color color, String title, String body) = switch (sync.status) {
      SyncStatus.signedOut => (
          Icons.cloud_off_rounded,
          KColors.focus,
          'Sync is off',
          sync.message ?? 'Everything stays on this phone until you sign in to your server.',
        ),
      SyncStatus.syncing => (Icons.cloud_sync_rounded, KColors.water, 'Syncing', _progressText(progress)),
      SyncStatus.idle when last == null => (
          Icons.cloud_queue_rounded,
          KColors.water,
          'Signed in',
          'The first sync starts in a moment.',
        ),
      SyncStatus.idle when sync.pending => (
          Icons.cloud_upload_rounded,
          KColors.water,
          'Changes waiting',
          'They go to your server shortly. Last synced ${syncWhen(last!, now)}',
        ),
      SyncStatus.idle => (Icons.cloud_done_rounded, KColors.success, 'Up to date', 'Last synced ${syncWhen(last!, now)}'),
      SyncStatus.error => (
          Icons.cloud_off_rounded,
          KColors.danger,
          'Sync is paused',
          sync.message ?? 'Something went wrong. Sync tries again soon.',
        ),
    };
    final total = progress?.total;
    final chips = <Widget>[
      if (sync.waking)
        const _Chip(
          icon: Icons.hourglass_top_rounded,
          color: KColors.protein,
          label: 'Waking the server up, this can take a minute',
        ),
      if (sync.status == SyncStatus.error && last != null)
        _Chip(icon: Icons.history_rounded, color: KColors.water, label: 'Last synced ${syncWhen(last, now)}'),
    ];
    return GlassCard(
      tint: color,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: IconBubble(key: ValueKey(icon), icon: icon, color: color, size: 52),
                  ),
                  if (sync.status == SyncStatus.syncing)
                    Positioned(right: -6, top: -6, child: PulsingDot(color: color, size: 8)),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Text(
                        title,
                        key: ValueKey(title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(body, style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
            ],
          ),
          if (sync.status == SyncStatus.syncing && total != null && total > 0) ...[
            const SizedBox(height: 14),
            KProgressBar(value: (progress!.done / total).clamp(0, 1).toDouble(), color: color, height: 6),
          ],
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            child: chips.isEmpty
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Wrap(spacing: 6, runSpacing: 6, children: chips),
                  ),
          ),
        ],
      ),
    );
  }

  static String _progressText(SyncProgress? p) {
    if (p == null) return 'Checking for changes';
    final total = p.total;
    if (p.sending && total != null) {
      return 'Sending ${fmtInt(p.done)} of ${fmtInt(total)} ${total == 1 ? 'change' : 'changes'}';
    }
    return p.done == 0 ? 'Checking for changes' : 'Received ${fmtInt(p.done)} ${p.done == 1 ? 'change' : 'changes'}';
  }
}

/// What sync does, in two lines.
class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          children: [
            const _Line(
              icon: Icons.sync_rounded,
              color: KColors.routine,
              text: 'All your entries and settings stay in step with your own server, so a lost phone loses '
                  'none of them and a new one starts where you left off.',
            ),
            const SizedBox(height: 12),
            const _Line(
              icon: Icons.photo_camera_rounded,
              color: KColors.progress,
              text: 'Photos stay on this phone. The server is yours alone: nothing goes anywhere else.',
            ),
          ],
        ),
      );
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBubble(icon: icon, color: color, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(text, style: context.text.bodyMedium),
            ),
          ),
        ],
      );
}

/// Who is signed in, to which server, and how much it holds.
class _AccountSection extends StatelessWidget {
  const _AccountSection({required this.sync});

  final SyncService sync;

  @override
  Widget build(BuildContext context) {
    final account = sync.account;
    final server = Uri.tryParse(sync.serverUrl ?? '');
    return _Group('Account', [
      _InfoRow(icon: Icons.person_rounded, color: KColors.routine, label: 'Signed in as', value: sync.email ?? ''),
      _InfoRow(
        icon: Icons.dns_rounded,
        color: KColors.focus,
        label: 'Server',
        value: server == null || server.host.isEmpty ? (sync.serverUrl ?? '') : server.host,
      ),
      _InfoRow(
        icon: Icons.cloud_rounded,
        color: KColors.study,
        label: 'On the server',
        value: account == null ? '…' : '${fmtInt(account.records)} ${account.records == 1 ? 'entry' : 'entries'}',
      ),
    ]);
  }
}

/// A label and its value. The value sits at the end of the row, or under
/// the label when both don't fit (a long email, or large text), so it stays
/// readable.
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.color, required this.label, required this.value});

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            IconBubble(icon: icon, color: color, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 2,
                children: [
                  Text(label, style: context.text.titleSmall),
                  Text(
                    value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// A rounded text field in the app's style.
class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    required this.icon,
    this.keyboard,
    this.obscure = false,
    this.autofill,
    this.trailing,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final TextInputType? keyboard;
  final bool obscure;
  final List<String>? autofill;
  final Widget? trailing;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: !obscure && keyboard != TextInputType.emailAddress,
      autofillHints: autofill,
      textInputAction: onSubmitted == null ? TextInputAction.next : TextInputAction.done,
      style: context.text.bodyLarge,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: context.text.bodyLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.7)),
        prefixIcon: Icon(icon, size: 20, color: k.inkMuted),
        suffixIcon: trailing,
        filled: true,
        fillColor: k.track,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
    );
  }
}

/// Dims a button and ignores taps while [busy] (with a small spinner) or
/// not [enabled].
class _Busy extends StatelessWidget {
  const _Busy({required this.busy, required this.child, this.enabled = true});

  final bool busy;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: busy || !enabled,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: busy || !enabled ? 0.55 : 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) ...[
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: context.k.inkMuted),
                ),
                const SizedBox(width: 10),
              ],
              child,
            ],
          ),
        ),
      );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.color, required this.label});

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 8),
              child: Text(
                title!.toUpperCase(),
                style: context.text.labelMedium?.copyWith(
                  color: context.k.inkMuted,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                ),
              ),
            ),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ],
      );
}

Future<bool> _ask(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  String cancel = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(cancel)),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action, style: const TextStyle(color: KColors.danger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    ) ??
    false;
