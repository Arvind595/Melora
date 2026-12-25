import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../sync/drive_store.dart';
import '../../sync/google_account.dart';
import '../../sync/sync_service.dart';
import '../app_scope.dart';
import '../shell/account_button.dart';
import '../shell/shell_controller.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/google.dart';
import '../widgets/panel.dart';
import 'restore_panel.dart';

/// Account and sync in a panel, with a way to the rest of the settings.
Future<void> showAccountPanel(BuildContext context) => showPanel<void>(
  context,
  maxWidth: 440,
  builder: (panel) {
    void leaveFor(Section section) {
      Navigator.of(panel).pop();
      panel.shell.go(section);
    }

    return PanelBody(
      title: 'Account and sync',
      actions: [
        MeloraButton(
          'Import a list',
          kind: ButtonKind.ghost,
          icon: LucideIcons.clipboardPaste,
          onPressed: () => leaveFor(Section.import),
        ),
        MeloraButton('Settings', icon: LucideIcons.settings, onPressed: () => leaveFor(Section.settings)),
      ],
      child: const AccountCard(),
    );
  },
);

/// Signing in, seeing how sync is doing, and signing out.
class AccountCard extends StatefulWidget {
  const AccountCard({super.key});

  @override
  State<AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<AccountCard> {
  String? _error;
  bool _working = false;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // Keeps "synced 2 minutes ago" true.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _try(Future<void> Function() work) async {
    setState(() {
      _error = null;
      _working = true;
    });
    final bridge = context.app.bridge;
    try {
      await work();
    } on AuthException catch (error) {
      if (mounted && error.message != 'Sign-in cancelled.') setState(() => _error = error.message);
    } on DriveException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      unawaited(bridge.focusWindow());
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _signIn() => _try(() async {
    final app = context.app, shell = context.shell;
    final before = app.library.length;
    final signedIn = await app.sync.signIn(
      onOtherAccount: (account, previous, onlyHere) =>
          _askAboutOtherAccount(context, account, previous, onlyHere: onlyHere),
    );
    if (!signedIn || app.sync.status != SyncStatus.idle) return;
    app.enricher.catchUp();
    final arrived = app.library.length - before;
    shell.say(
      arrived > 0 ? 'Brought in ${plural(arrived, 'item')} from your other devices' : 'Your library is now in sync',
    );
  });

  Future<void> _signOut() async {
    final app = context.app;
    final remove = await showPanel<bool>(
      context,
      builder: (panel) => PanelBody(
        title: 'Sign out?',
        subtitle: 'Your library stays in your Google account and on your other devices.',
        actions: [
          MeloraButton(
            'Remove from this device',
            kind: ButtonKind.danger,
            onPressed: () => Navigator.of(panel).pop(true),
          ),
          MeloraButton('Keep it here', kind: ButtonKind.primary, onPressed: () => Navigator.of(panel).pop(false)),
        ],
        child: Text(
          'Keep a copy of the library on this device? Without an account, changes made here stay here.',
          style: MeloraText.body.copyWith(color: panel.colors.ink2),
        ),
      ),
    );
    if (remove == null || !mounted) return;
    await _try(() => app.sync.signOut(removeLibrary: remove));
  }

  Future<void> _deleteCloudCopy() async {
    final app = context.app, shell = context.shell;
    final sure = await showPanel<bool>(
      context,
      builder: (panel) => PanelBody(
        title: 'Delete the copy in Google Drive?',
        actions: [
          MeloraButton('Cancel', kind: ButtonKind.ghost, onPressed: () => Navigator.of(panel).pop(false)),
          MeloraButton('Delete and sign out', kind: ButtonKind.danger, onPressed: () => Navigator.of(panel).pop(true)),
        ],
        child: Text(
          'This removes everything Melora stored in your Google account, and signs you out here. The library on '
          'this device stays. Any other device that is still signed in uploads its library again when it next syncs, '
          'so sign out there first.',
          style: MeloraText.body.copyWith(color: panel.colors.ink2),
        ),
      ),
    );
    if (!(sure ?? false) || !mounted) return;
    await _try(() async {
      await app.sync.deleteCloudCopy();
      shell.say('Deleted the copy in Google Drive');
    });
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.app.sync;
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([sync, context.app.library]),
      builder: (context, _) => AnimatedSize(
        duration: context.motion(280),
        curve: MeloraCurves.emphasized,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            if (sync.account case final account?)
              ..._signedIn(context, sync, account)
            else
              ..._signedOut(context, sync),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2, right: 10),
                      child: Icon(LucideIcons.circleAlert, size: 17, color: c.danger),
                    ),
                    Expanded(
                      child: Text(error, style: MeloraText.body.copyWith(fontSize: 14, color: c.danger)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _signedOut(BuildContext context, SyncService sync) {
    final c = context.colors;
    if (sync.status == SyncStatus.signingIn) {
      return [
        Row(
          children: [
            const AccountAvatar(size: 44),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                Theme.of(context).platform == TargetPlatform.windows
                    ? 'Finish signing in on the Google page that opened in your browser.'
                    : 'Waiting for Google…',
                style: MeloraText.body.copyWith(color: c.ink2),
              ),
            ),
          ],
        ),
        MeloraButton('Cancel', onPressed: sync.cancelSignIn),
      ];
    }
    return [
      Text(
        'Sign in and your library, sets, notes and ratings follow you between your phone and your PC.',
        style: MeloraText.body.copyWith(color: c.ink2),
      ),
      GoogleButton(onPressed: _working ? null : _signIn),
      _Fact(
        LucideIcons.shieldCheck,
        'Kept in a private folder in your own Google Drive. Melora can’t see your other files.',
      ),
      if (!context.app.library.isEmpty)
        _Fact(
          LucideIcons.combine,
          'The ${plural(context.app.library.length, 'item')} on this device will be added to what is in your account.',
        ),
    ];
  }

  List<Widget> _signedIn(BuildContext context, SyncService sync, GoogleAccount account) {
    final c = context.colors;
    final attention = sync.status == SyncStatus.needsAttention;
    final busy = sync.status == SyncStatus.syncing || sync.status == SyncStatus.signingIn;
    return [
      Row(
        children: [
          const AccountAvatar(size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  account.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MeloraText.title.copyWith(fontSize: 17, color: c.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  account.name.isEmpty ? syncLine(sync) : account.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MeloraText.meta.copyWith(color: c.ink3),
                ),
              ],
            ),
          ),
        ],
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        constraints: const BoxConstraints(minHeight: 56),
        decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(syncLine(sync), style: MeloraText.label.copyWith(color: attention ? c.danger : c.ink)),
                  if (sync.message case final message?)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(message, style: MeloraText.meta.copyWith(color: c.ink2)),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (attention && sync.problem == AuthProblem.expired)
              MeloraButton(
                'Sign in again',
                small: true,
                kind: ButtonKind.primary,
                onPressed: () => _try(sync.signInAgain),
              )
            else
              MeloraIconButton(
                LucideIcons.refreshCw,
                tooltip: 'Sync now',
                onPressed: busy ? null : () => unawaited(sync.syncNow()),
              ),
          ],
        ),
      ),
      if (sync.status == SyncStatus.signingIn)
        MeloraButton('Cancel', onPressed: sync.cancelSignIn)
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            MeloraButton('Sign out', icon: LucideIcons.logOut, small: true, onPressed: _working ? null : _signOut),
            MeloraButton(
              'Delete cloud copy',
              small: true,
              kind: ButtonKind.ghost,
              onPressed: _working ? null : _deleteCloudCopy,
            ),
          ],
        ),
    ];
  }
}

Future<JoinChoice> _askAboutOtherAccount(
  BuildContext context,
  GoogleAccount account,
  String previous, {
  required bool onlyHere,
}) async =>
    await showPanel<JoinChoice>(
      context,
      builder: (panel) => PanelBody(
        title: 'Use a different account?',
        subtitle: 'The library on this device belongs to $previous. You signed in as ${account.email}.',
        actions: [
          MeloraButton('Cancel', kind: ButtonKind.ghost, onPressed: () => Navigator.of(panel).pop(JoinChoice.cancel)),
          if (onlyHere) MeloraButton('Back up first', icon: LucideIcons.download, onPressed: () => saveBackup(panel)),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            _Choice(
              icon: LucideIcons.combine,
              title: 'Combine them',
              text: 'Add what is on this device to ${account.email}.',
              onTap: () => Navigator.of(panel).pop(JoinChoice.combine),
            ),
            _Choice(
              icon: LucideIcons.replace,
              title: 'Switch libraries',
              text: onlyHere
                  ? 'Show only the library of ${account.email}. What changed here since you signed out is only on '
                        'this device, and will be gone.'
                  : 'Show only the library of ${account.email}. The other one stays in its own account.',
              onTap: () => Navigator.of(panel).pop(JoinChoice.startFresh),
            ),
          ],
        ),
      ),
    ) ??
    JoinChoice.cancel;

class _Choice extends StatelessWidget {
  const _Choice({required this.icon, required this.title, required this.text, required this.onTap});
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      radius: 18,
      give: 0.985,
      builder: (context, states) => AnimatedContainer(
        duration: context.motion(160),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: states.hovered ? c.high : c.raised, borderRadius: BorderRadius.circular(18)),
        child: Row(
          children: [
            Icon(icon, size: 21, color: c.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: MeloraText.title.copyWith(color: c.ink)),
                  const SizedBox(height: 3),
                  Text(text, style: MeloraText.meta.copyWith(color: c.ink3)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: c.ink3),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: MeloraText.meta.copyWith(color: c.ink3, height: 1.4)),
        ),
      ],
    );
  }
}
