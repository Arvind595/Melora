import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/cover_loader.dart';
import '../../sync/google_account.dart';
import '../../sync/sync_service.dart';
import '../app_scope.dart';
import '../panels/account_panel.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/google.dart';

/// One line on how sync is doing.
String syncLine(SyncService sync) => switch (sync.status) {
  SyncStatus.signedOut => 'Not syncing',
  SyncStatus.signingIn => 'Signing in…',
  SyncStatus.syncing => 'Syncing…',
  SyncStatus.waiting => 'Offline, will sync later',
  SyncStatus.needsAttention => 'Sync needs you',
  SyncStatus.idle when sync.hasUnsyncedChanges => 'Changes waiting to sync',
  SyncStatus.idle => switch (sync.lastSynced) {
    final last? => 'Synced ${relativeTime(last.millisecondsSinceEpoch)}',
    null => 'Signed in',
  },
};

/// The account picture with a ring that shows sync at work.
class AccountAvatar extends StatefulWidget {
  const AccountAvatar({this.size = 36, super.key});
  final double size;

  @override
  State<AccountAvatar> createState() => _AccountAvatarState();
}

class _AccountAvatarState extends State<AccountAvatar> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  late final SyncService _sync = context.app.sync;
  bool _busy = false;
  Timer? _linger;

  @override
  void initState() {
    super.initState();
    _sync.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  void _update() {
    if (!mounted) return;
    final busy = _sync.status == SyncStatus.syncing || _sync.status == SyncStatus.signingIn;
    _linger?.cancel();
    if (busy) {
      setState(() => _busy = true);
      if (!context.reducedMotion && !_turn.isAnimating) _turn.repeat();
    } else {
      // A sync can take a tenth of a second. Let the ring be seen.
      _linger = Timer(const Duration(milliseconds: 900), () {
        _turn.stop();
        if (mounted) setState(() => _busy = false);
      });
      setState(() {});
    }
  }

  @override
  void dispose() {
    _linger?.cancel();
    _sync.removeListener(_update);
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final account = _sync.account;
    final dot = switch (_sync.status) {
      SyncStatus.waiting => c.warn,
      SyncStatus.needsAttention => c.danger,
      _ => null,
    };
    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedOpacity(
            opacity: _busy ? 1 : 0,
            duration: context.motion(260),
            child: CustomPaint(
              painter: ArcPainter(turn: _turn, color: c.accent),
            ),
          ),
          AnimatedPadding(
            duration: context.motion(260),
            curve: MeloraCurves.emphasized,
            padding: EdgeInsets.all(_busy ? 4.5 : 1.5),
            child: account == null
                ? DecoratedBox(
                    decoration: BoxDecoration(color: c.raised, shape: BoxShape.circle),
                    child: Icon(LucideIcons.user, size: widget.size * 0.48, color: c.ink2),
                  )
                : AccountPicture(account),
          ),
          if (dot != null)
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: dot,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.canvas, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The user's photo, or their initial.
class AccountPicture extends StatelessWidget {
  const AccountPicture(this.account, {super.key});
  final GoogleAccount account;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ClipOval(
      child: ColoredBox(
        color: c.accentSoft,
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            LayoutBuilder(
              builder: (context, box) => Center(
                child: Text(
                  account.displayName.characters.first.toUpperCase(),
                  textScaler: TextScaler.noScaling,
                  style: archivo(box.maxWidth * 0.44, weight: 720, height: 1, color: c.accent),
                ),
              ),
            ),
            if (account.photoUrl case final photo?)
              Image(
                image: CoverImage(context.app.covers, [photo]),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

/// Opens the account panel. Sits in the top corner on phones.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.app.sync;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, child) => Pressable(
        onTap: () => showAccountPanel(context),
        label: 'Account and sync. ${syncLine(sync)}',
        radius: 22,
        give: 0.9,
        builder: (_, _) => child!,
      ),
      child: const Padding(padding: EdgeInsets.all(4), child: AccountAvatar()),
    );
  }
}
