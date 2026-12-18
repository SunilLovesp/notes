import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../services/attachments.dart';
import '../../services/auth_service.dart';
import '../../services/sync_service.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/appearance_pickers.dart';
import '../../widgets/common.dart';
import '../../widgets/emoji_picker.dart';
import '../../widgets/large_title_page.dart';
import '../../widgets/privacy_points.dart';
import '../../navigation.dart';
import '../home/customize_dashboard_sheet.dart';
import '../tags/tags_screen.dart';
import 'notification_settings.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _editText(
    BuildContext context, {
    required String title,
    required String initial,
    required ValueChanged<String> onSave,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
          ),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null && result.trim().isNotEmpty) onSave(result.trim());
  }

  Future<void> _signInWithApple(BuildContext context) async {
    final settings = context.read<SettingsStore>();
    try {
      final r = await context.read<AuthService>().signInWithApple();
      settings.signInWithApple(userId: r.userId, name: r.name, email: r.email);
      Haptics.medium();
      if (context.mounted) showToast(context, 'Signed in with Apple');
    } on AuthException catch (e) {
      if (!e.cancelled && context.mounted) showToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final settings = context.watch<SettingsStore>();
    final sync = context.watch<SyncService>();
    final isApple = settings.account == AccountKind.apple;

    return LargeTitlePage(
      title: 'Settings',
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        SliverToBoxAdapter(
          child: GroupedSection(
            header: 'Account',
            children: [
              GroupedRow(
                icon: CupertinoIcons.person_fill,
                title: 'Name',
                value: settings.displayName?.isNotEmpty == true ? settings.displayName : 'Add your name',
                onTap: () => _editText(
                  context,
                  title: 'Your name',
                  initial: settings.displayName ?? '',
                  onSave: settings.setDisplayName,
                ),
              ),
              GroupedRow(
                icon: isApple ? Icons.apple : CupertinoIcons.person_crop_circle,
                iconColor: c.ink,
                title: isApple ? 'Signed in with Apple' : 'Guest mode',
                value: isApple ? settings.email : null,
                showChevron: false,
              ),
              if (!isApple)
                GroupedRow(
                  icon: Icons.apple,
                  iconColor: c.ink,
                  title: 'Sign in with Apple',
                  onTap: () => _signInWithApple(context),
                ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: GroupedSection(
            header: 'Workspace',
            footer: settings.iCloudSync
                ? 'Your workspace will sync through your private iCloud account.'
                : 'Your workspace is stored only on this device.',
            children: [
              GroupedRow(
                icon: CupertinoIcons.square_grid_2x2,
                title: 'Name',
                value: settings.workspaceName,
                onTap: () => _editText(
                  context,
                  title: 'Workspace name',
                  initial: settings.workspaceName,
                  onSave: (v) => settings.setWorkspace(name: v),
                ),
              ),
              GroupedRow(
                icon: CupertinoIcons.smiley,
                title: 'Icon',
                trailing: Text(settings.workspaceEmoji, style: const TextStyle(fontSize: 20)),
                showChevron: true,
                onTap: () async {
                  final e = await pickEmoji(context);
                  if (e != null && e.isNotEmpty) settings.setWorkspace(emoji: e);
                },
              ),
              GroupedRow(
                icon: CupertinoIcons.cloud,
                iconColor: c.blue,
                title: 'iCloud Sync',
                trailing: CupertinoSwitch(
                  value: settings.iCloudSync,
                  activeTrackColor: c.accent,
                  onChanged: (v) {
                    Haptics.selection();
                    settings.setICloudSync(v);
                    sync.configure(enabled: v);
                  },
                ),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text('APPEARANCE', style: AppType.overline.copyWith(color: c.inkTertiary)),
                ),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ThemeModePicker(),
                      const SizedBox(height: 18),
                      Divider(color: c.separator),
                      const SizedBox(height: 14),
                      Text('Accent color', style: AppType.subhead.copyWith(color: c.inkSecondary)),
                      const SizedBox(height: 12),
                      const AccentPicker(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: NotificationSettingsSection()),
        SliverToBoxAdapter(
          child: GroupedSection(
            header: 'General',
            children: [
              GroupedRow(
                icon: CupertinoIcons.house,
                title: 'Customize Home',
                onTap: () => showCustomizeDashboard(context),
              ),
              GroupedRow(
                icon: CupertinoIcons.tag,
                title: 'Tags',
                value: '${context.watch<WorkspaceStore>().tags.length}',
                onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => const TagsScreen())),
              ),
              GroupedRow(
                icon: CupertinoIcons.square_on_square,
                title: 'Templates',
                onTap: () => openTemplates(context),
              ),
              GroupedRow(
                icon: CupertinoIcons.waveform,
                title: 'Haptic feedback',
                trailing: CupertinoSwitch(
                  value: settings.haptics,
                  activeTrackColor: c.accent,
                  onChanged: (v) {
                    settings.setHaptics(v);
                    Haptics.selection();
                  },
                ),
              ),
              GroupedRow(
                icon: CupertinoIcons.hand_raised,
                title: 'Privacy',
                onTap: () => showAppSheet(
                  context,
                  builder: (ctx) => SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Your privacy', style: AppType.title2.copyWith(color: ctx.colors.ink)),
                          const SizedBox(height: 20),
                          const PrivacyPoints(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: GroupedSection(
            footer: 'Signing out removes this workspace from the device.',
            children: [
              GroupedRow(
                icon: CupertinoIcons.square_arrow_right,
                title: isApple ? 'Sign out' : 'Reset and start over',
                destructive: true,
                onTap: () async {
                  final ok = await confirmDestructive(
                    context,
                    title: isApple ? 'Sign out?' : 'Reset the app?',
                    message: settings.iCloudSync
                        ? 'Local data on this device will be removed.'
                        : 'All notes, tasks and collections on this device will be permanently deleted.',
                    action: isApple ? 'Sign out' : 'Delete everything',
                  );
                  if (!ok || !context.mounted) return;
                  context.read<WorkspaceStore>().reset();
                  await Attachments.deleteAll();
                  sync.configure(enabled: false);
                  await settings.signOut();
                },
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Center(
            child: Text('Version 1.0.0', style: AppType.footnote.copyWith(color: c.inkTertiary)),
          ),
        ),
      ],
    );
  }
}
