import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../navigation.dart';
import '../../services/attachments.dart';
import '../../services/auth_service.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../sync/sync_engine.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/emoji_picker.dart';
import '../../widgets/large_title_page.dart';
import '../home/customize_dashboard_sheet.dart';
import '../tags/tags_screen.dart';
import 'data_pages.dart';
import 'notification_settings.dart';
import 'personalize_pages.dart';
import 'plus_pages.dart';
import 'security_pages.dart';
import 'system_pages.dart';
import 'settings_widgets.dart';

const appVersion = '1.0.0';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<SettingsStore>();
    final sync = context.watch<SyncEngine>();
    final store = context.watch<WorkspaceStore>();
    void go(Widget page) => pushSettings(context, page);

    return LargeTitlePage(
      title: 'Settings',
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        SliverToBoxAdapter(child: _AccountCard(onTap: () => go(const AccountPage()))),
        const SliverToBoxAdapter(child: PlusCard()),
        SliverToBoxAdapter(
          child: GroupedSection(
            header: 'Personalize',
            children: [
              GroupedRow(
                icon: CupertinoIcons.circle_lefthalf_fill,
                title: 'Appearance',
                value: switch (s.themeMode) {
                  ThemeMode.light => 'Light',
                  ThemeMode.dark => 'Dark',
                  ThemeMode.system => 'System',
                },
                onTap: () => go(const AppearancePage()),
              ),
              GroupedRow(
                icon: CupertinoIcons.paintbrush,
                title: 'Themes',
                value: s.tone.label,
                onTap: () => go(const ThemesPage()),
              ),
              GroupedRow(icon: CupertinoIcons.app, title: 'App Icon', onTap: () => go(const AppIconPage())),
              GroupedRow(
                icon: CupertinoIcons.textformat_size,
                title: 'Typography',
                value: s.editorFont.label,
                onTap: () => go(const TypographyPage()),
              ),
              GroupedRow(
                icon: CupertinoIcons.pencil_outline,
                title: 'Editor',
                onTap: () => go(const EditorPrefsPage()),
              ),
              GroupedRow(
                icon: CupertinoIcons.arrow_up_arrow_down,
                title: 'Sorting & Layout',
                onTap: () => go(const DefaultsPage()),
              ),
              GroupedRow(icon: CupertinoIcons.house, title: 'Home', onTap: () => showCustomizeDashboard(context)),
              GroupedRow(
                icon: CupertinoIcons.tag,
                title: 'Tags',
                value: '${store.tags.length}',
                onTap: () => go(const TagsScreen()),
              ),
              GroupedRow(
                icon: CupertinoIcons.square_on_square,
                title: 'Templates',
                onTap: () => openTemplates(context),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: GroupedSection(
            children: [
              GroupedRow(
                icon: CupertinoIcons.bell,
                title: 'Notifications',
                value: s.notificationsEnabled ? 'On' : 'Off',
                onTap: () => go(const SettingsPage(title: 'Notifications', children: [NotificationSettingsSection()])),
              ),
              GroupedRow(
                icon: CupertinoIcons.square_grid_2x2,
                title: 'Widgets & Siri',
                onTap: () => go(const WidgetsSiriPage()),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: GroupedSection(
            header: 'Privacy & Security',
            children: [
              GroupedRow(
                icon: CupertinoIcons.lock_shield,
                title: 'Face ID & Locked Notes',
                value: s.appLockEnabled ? 'On' : 'Off',
                onTap: () => go(const FaceIdPage()),
              ),
              GroupedRow(icon: CupertinoIcons.hand_raised, title: 'Privacy', onTap: () => go(const PrivacyPage())),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: GroupedSection(
            header: 'Data',
            children: [
              GroupedRow(
                icon: CupertinoIcons.cloud,
                iconColor: c.blue,
                title: 'iCloud Sync',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(s.iCloudSync ? syncLabel(sync) : 'Off', style: AppType.body.copyWith(color: c.inkSecondary)),
                    const SizedBox(width: 6),
                  ],
                ),
                showChevron: true,
                onTap: () => go(const ICloudPage()),
              ),
              GroupedRow(icon: CupertinoIcons.chart_pie, title: 'Storage', onTap: () => go(const StoragePage())),
              GroupedRow(icon: CupertinoIcons.square_arrow_up, title: 'Export', onTap: () => go(const ExportPage())),
              GroupedRow(icon: CupertinoIcons.archivebox, title: 'Backup', onTap: () => go(const BackupPage())),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: GroupedSection(
            children: [
              GroupedRow(
                icon: CupertinoIcons.info_circle,
                title: 'About',
                value: 'Version $appVersion',
                onTap: () => go(const AboutPage()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<SettingsStore>();
    final name = (s.displayName?.trim().isNotEmpty ?? false) ? s.displayName!.trim() : 'Your account';
    final initials = name
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 24),
      child: Pressable(
        onTap: onTap,
        semanticLabel: '$name, ${s.account == AccountKind.apple ? 'signed in with Apple' : 'guest'}. Account settings',
        child: AppCard(
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: c.accentSoft,
                child: Text(
                  initials.isEmpty ? '?' : initials,
                  textScaler: TextScaler.noScaling,
                  style: AppType.headline.copyWith(color: c.accent),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppType.headline.copyWith(color: c.ink)),
                    Text(
                      '${s.workspaceEmoji} ${s.workspaceName} · ${s.account == AccountKind.apple ? 'Apple Account' : 'Guest'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.footnote.copyWith(color: c.inkSecondary),
                    ),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_forward, size: 16, color: c.inkTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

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
  controller.dispose();
  if (result != null && result.trim().isNotEmpty) onSave(result.trim());
}

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  Future<void> _signInWithApple(BuildContext context) async {
    final settings = context.read<SettingsStore>();
    try {
      final r = await context.read<AuthService>().signInWithApple();
      settings.signInWithApple(userId: r.userId, name: r.name, email: r.email);
      Haptics.medium();
      if (context.mounted) showAppSnackBar(context, 'Signed in with Apple');
    } on AuthException catch (e) {
      if (!e.cancelled && context.mounted) showAppSnackBar(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<SettingsStore>();
    final isApple = s.account == AccountKind.apple;
    return SettingsPage(
      title: 'Account',
      children: [
        GroupedSection(
          header: 'You',
          children: [
            GroupedRow(
              icon: CupertinoIcons.person_fill,
              title: 'Name',
              value: s.displayName?.isNotEmpty == true ? s.displayName : 'Add your name',
              onTap: () =>
                  _editText(context, title: 'Your name', initial: s.displayName ?? '', onSave: s.setDisplayName),
            ),
            GroupedRow(
              icon: isApple ? Icons.apple : CupertinoIcons.person_crop_circle,
              iconColor: c.ink,
              title: isApple ? 'Signed in with Apple' : 'Guest',
              value: isApple ? s.email : null,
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
        GroupedSection(
          header: 'Workspace',
          children: [
            GroupedRow(
              icon: CupertinoIcons.square_grid_2x2,
              title: 'Name',
              value: s.workspaceName,
              onTap: () => _editText(
                context,
                title: 'Workspace name',
                initial: s.workspaceName,
                onSave: (v) => s.setWorkspace(name: v),
              ),
            ),
            GroupedRow(
              icon: CupertinoIcons.smiley,
              title: 'Icon',
              trailing: Text(s.workspaceEmoji, style: const TextStyle(fontSize: 20)),
              showChevron: true,
              onTap: () async {
                final e = await pickEmoji(context);
                if (e != null && e.isNotEmpty) s.setWorkspace(emoji: e);
              },
            ),
          ],
        ),
        GroupedSection(
          footer: 'Signing out or resetting removes this workspace from this iPhone. Make a backup first if you want to keep it.',
          children: [
            GroupedRow(
              icon: CupertinoIcons.square_arrow_right,
              title: isApple ? 'Sign out' : 'Reset and start over',
              destructive: true,
              onTap: () async {
                final ok = await confirmDestructive(
                  context,
                  title: isApple ? 'Sign out?' : 'Reset the app?',
                  message: 'All notes, tasks and collections on this iPhone will be removed.',
                  action: isApple ? 'Sign out' : 'Delete everything',
                );
                if (!ok || !context.mounted) return;
                context.read<SyncEngine>().setEnabled(false);
                context.read<WorkspaceStore>().reset();
                await Attachments.deleteAll();
                await s.secure?.delete('apple-user-id');
                await s.signOut();
              },
            ),
          ],
        ),
      ],
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SettingsPage(
      title: 'About',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 24),
          child: Column(
            children: [
              Text('Notes', style: AppType.title1.copyWith(color: c.ink)),
              const SizedBox(height: 4),
              Text('Version $appVersion', style: AppType.subhead.copyWith(color: c.inkSecondary)),
              const SizedBox(height: 8),
              Text(
                'A calm place for your notes, tasks and ideas.',
                textAlign: TextAlign.center,
                style: AppType.subhead.copyWith(color: c.inkSecondary),
              ),
            ],
          ),
        ),
        GroupedSection(
          children: [
            GroupedRow(
              icon: CupertinoIcons.hand_raised,
              title: 'Privacy',
              onTap: () => pushSettings(context, const PrivacyPage()),
            ),
            GroupedRow(
              icon: CupertinoIcons.doc_text,
              title: 'Open-source licenses',
              onTap: () => showLicensePage(context: context, applicationName: 'Notes', applicationVersion: appVersion),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.page + 4),
          child: Text('Made with Flutter.', style: AppType.footnote.copyWith(color: c.inkTertiary)),
        ),
      ],
    );
  }
}
