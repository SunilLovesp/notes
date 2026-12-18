import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../security/app_lock.dart';
import '../../security/authenticator.dart';
import '../../security/note_lock.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'settings_widgets.dart';

class FaceIdPage extends StatefulWidget {
  const FaceIdPage({super.key});

  @override
  State<FaceIdPage> createState() => _FaceIdPageState();
}

class _FaceIdPageState extends State<FaceIdPage> {
  AuthInfo? _info;

  @override
  void initState() {
    super.initState();
    context.read<Authenticator>().info().then((i) => mounted ? setState(() => _info = i) : null);
  }

  Future<void> _showRecoveryKey() async {
    final r = await context.read<NoteLockService>().recoveryKey();
    if (!mounted || r.error == '') return;
    if (r.error != null) return showAppSnackBar(context, r.error!);
    final c = context.colors;
    await showAppSheet<void>(
      context,
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Recovery key', style: AppType.title2.copyWith(color: c.ink)),
                const SizedBox(height: 8),
                Text(
                  'Keep this somewhere safe, such as a password manager. You need it to open your locked notes on '
                  'another iPhone or after erasing this one. Anyone with this key and your notes data can read your '
                  'locked notes.',
                  style: AppType.subhead.copyWith(color: c.inkSecondary),
                ),
                const SizedBox(height: 16),
                AppCard(
                  child: SelectableText(
                    r.key!,
                    style: AppType.body.copyWith(fontFamily: 'Menlo', color: c.ink, height: 1.6),
                  ),
                ),
                const SizedBox(height: 16),
                PrimaryButton(
                  label: 'Copy',
                  icon: CupertinoIcons.doc_on_doc,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: r.key!));
                    Haptics.light();
                    Navigator.pop(ctx);
                    showAppSnackBar(context, 'Recovery key copied');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _enterRecoveryKey() async {
    final controller = TextEditingController();
    final text = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Enter recovery key'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(controller: controller, autofocus: true, autocorrect: false, maxLines: 3),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Use Key'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || !mounted) return;
    final err = await context.read<NoteLockService>().importRecoveryKey(context.read<WorkspaceStore>(), text);
    if (mounted) showAppSnackBar(context, err ?? 'Recovery key saved. Locked notes can be opened on this iPhone.');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsStore>();
    final store = context.watch<WorkspaceStore>();
    final lock = context.read<AppLockController>();
    final method = _info?.methodName ?? 'Face ID';
    final lockedCount = store.lockedNotes.length;
    String after(int m) => m == 0 ? 'Immediately' : (m < 60 ? 'After $m min' : 'After 1 hour');

    return SettingsPage(
      title: '$method & Privacy',
      children: [
        if (_info?.passcodeNotSet ?? false)
          InfoCard(
            icon: CupertinoIcons.exclamationmark_triangle,
            color: Theme.of(context).colorScheme.error,
            title: 'Set a device passcode',
            body: 'App Lock and locked notes need a passcode on this iPhone (Settings › $method & Passcode).',
          ),
        GroupedSection(
          header: 'App Lock',
          footer: 'Asks for $method when you open Notes. If $method doesn\'t work, your iPhone passcode unlocks it.',
          children: [
            SwitchRow(
              icon: CupertinoIcons.lock_shield,
              title: 'Require $method',
              value: s.appLockEnabled,
              onChanged: (v) async {
                final err = await lock.setEnabled(v);
                if (err != null && context.mounted) showAppSnackBar(context, err);
              },
            ),
            if (s.appLockEnabled)
              GroupedRow(
                icon: CupertinoIcons.timer,
                title: 'Lock',
                value: after(s.lockAfterMinutes),
                onTap: () async {
                  final m = await showCupertinoModalPopup<int>(
                    context: context,
                    builder: (ctx) => CupertinoActionSheet(
                      title: const Text('Lock after leaving the app'),
                      actions: [
                        for (final m in [0, 1, 5, 15, 60])
                          CupertinoActionSheetAction(
                            isDefaultAction: m == s.lockAfterMinutes,
                            onPressed: () => Navigator.pop(ctx, m),
                            child: Text(after(m)),
                          ),
                      ],
                      cancelButton: CupertinoActionSheetAction(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                    ),
                  );
                  if (m != null) s.setSecurity(lockAfter: m);
                },
              ),
            SwitchRow(
              icon: CupertinoIcons.eye_slash,
              title: 'Hide in app switcher',
              value: s.hideInAppSwitcher || s.appLockEnabled,
              onChanged: s.appLockEnabled ? null : (v) => s.setSecurity(hideSwitcher: v),
            ),
          ],
        ),
        GroupedSection(
          header: 'Locked notes',
          footer: lockedCount == 0
              ? 'Lock a note from its ⋯ menu. Locked notes need $method or your passcode to open.'
              : '$lockedCount locked ${lockedCount == 1 ? 'note' : 'notes'}.',
          children: [
            GroupedRow(icon: CupertinoIcons.lock_rotation, title: 'Show recovery key', onTap: _showRecoveryKey),
            GroupedRow(icon: CupertinoIcons.arrow_down_doc, title: 'Enter recovery key', onTap: _enterRecoveryKey),
          ],
        ),
        const _ProtectionExplainer(),
      ],
    );
  }
}

/// Plain statements of what is and isn't protected. No end-to-end claims.
class _ProtectionExplainer extends StatelessWidget {
  const _ProtectionExplainer();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        InfoCard(
          icon: CupertinoIcons.device_phone_portrait,
          title: 'On this iPhone',
          body:
              'Notes, attachments and backups are stored in the app\'s private storage with iOS Data Protection: '
              'they can\'t be read while your iPhone is locked. App Lock controls who can open the app.',
        ),
        InfoCard(
          icon: CupertinoIcons.lock,
          title: 'Locked notes',
          body:
              'The text of a locked note is encrypted with AES-256-GCM using a key stored in this iPhone\'s Keychain. '
              'Attachments inside locked notes are protected by iOS Data Protection but are not encrypted by the app.',
        ),
        InfoCard(
          icon: CupertinoIcons.cloud,
          title: 'Not end-to-end encrypted',
          body:
              'When iCloud sync is on, notes are stored in your private iCloud database and protected by Apple\'s '
              'standard iCloud encryption. This app does not add end-to-end encryption, except that locked notes stay '
              'encrypted with the key from this iPhone.',
        ),
      ],
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const SettingsPage(
      title: 'Privacy',
      children: [
        InfoCard(
          icon: CupertinoIcons.eye_slash,
          title: 'No tracking or analytics',
          body:
              'The app has no analytics, advertising or third-party tracking, and its diagnostic logs never include '
              'note content.',
        ),
        InfoCard(
          icon: CupertinoIcons.device_phone_portrait,
          title: 'Your data stays yours',
          body:
              'Everything is stored on this iPhone. Nothing is sent to us. With iCloud sync on, your notes go to your '
              'own private iCloud database, which only your Apple Account can access.',
        ),
        InfoCard(
          icon: CupertinoIcons.person_crop_circle_badge_checkmark,
          title: 'Sign in with Apple',
          body: 'Only shares what you allow. Your Apple account identifier is kept in the Keychain on this device.',
        ),
        _ProtectionExplainer(),
      ],
    );
  }
}
