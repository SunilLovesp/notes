import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../navigation.dart';
import '../../premium/paywall.dart';
import '../../premium/plus.dart';
import '../../services/attachments.dart';
import '../../services/backup.dart';
import '../../services/native_bridge.dart';
import '../../services/note_export.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../sync/sync_engine.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'settings_widgets.dart';

// ---------------------------------------------------------------------------
// iCloud
// ---------------------------------------------------------------------------

class ICloudPage extends StatelessWidget {
  const ICloudPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<SettingsStore>();
    final sync = context.watch<SyncEngine>();
    final store = context.read<WorkspaceStore>();
    final pending = s.iCloudSync ? sync.pendingChanges : 0;

    return SettingsPage(
      title: 'iCloud Sync',
      children: [
        GroupedSection(
          footer:
              'Notes, folders, tags, tasks, templates and attachments sync through your private iCloud database. '
              'Everything works offline; changes sync when a connection is available.',
          children: [
            SwitchRow(
              icon: CupertinoIcons.cloud,
              iconColor: c.blue,
              title: 'Sync with iCloud',
              value: s.iCloudSync,
              onChanged: (v) {
                Haptics.selection();
                s.setICloudSync(v);
                sync.setEnabled(v);
              },
            ),
          ],
        ),
        if (s.iCloudSync) ...[
          GroupedSection(
            header: 'Status',
            children: [
              GroupedRow(
                icon: CupertinoIcons.info,
                title: 'Status',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (sync.phase == SyncPhase.syncing)
                      const CupertinoActivityIndicator(radius: 8)
                    else
                      const SyncStatusIcon(size: 18),
                    const SizedBox(width: 6),
                    Text(syncLabel(sync), style: AppType.body.copyWith(color: c.inkSecondary)),
                  ],
                ),
              ),
              GroupedRow(icon: CupertinoIcons.arrow_up_circle, title: 'Changes waiting', value: '$pending'),
              if (sync.nextRetry != null)
                GroupedRow(icon: CupertinoIcons.clock, title: 'Next attempt', value: Fmt.time(sync.nextRetry!)),
              GroupedRow(
                icon: CupertinoIcons.arrow_2_circlepath,
                title: 'Sync now',
                onTap: sync.phase == SyncPhase.syncing ? null : sync.syncNow,
              ),
            ],
          ),
          if (sync.message != null)
            InfoCard(icon: CupertinoIcons.exclamationmark_circle, title: 'Sync', body: sync.message!),
          if (sync.phase == SyncPhase.notConfigured)
            const InfoCard(
              icon: CupertinoIcons.wrench,
              title: 'iCloud isn\'t set up for this app yet',
              body:
                  'iCloud sync needs the app to be signed with an Apple Developer Program account that has iCloud '
                  '(CloudKit) enabled. Until then everything stays on this iPhone, and changes will sync once it\'s set up.',
            ),
          if (sync.conflictCopies.isNotEmpty)
            GroupedSection(
              header: 'Conflicts resolved',
              footer:
                  'These notes were edited on two devices at once. The newest edit was kept; the other version was '
                  'saved as a separate note so nothing was lost.',
              children: [
                for (final id in sync.conflictCopies.take(10))
                  if (store.note(id) != null)
                    GroupedRow(
                      icon: CupertinoIcons.doc_on_doc,
                      title: store.note(id)!.displayTitle,
                      onTap: () => openNote(context, store.note(id)!),
                    ),
              ],
            ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Storage
// ---------------------------------------------------------------------------

class StoragePage extends StatefulWidget {
  const StoragePage({super.key});

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  ({int attachments, int attachmentBytes, int thumbBytes, int backupBytes, List<(Note, Attachment)> largest})? _usage;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final store = context.read<WorkspaceStore>();
    var count = 0, bytes = 0, thumbs = 0;
    final all = <(Note, Attachment)>[];
    if (Attachments.isReady) {
      for (final n in store.notes) {
        for (final b in n.blocks.where((b) => b.file != null && Attachments.exists(b.file))) {
          final size = await Attachments.file(b.file!).length();
          all.add((n, Attachment(b.fileName ?? b.file!, size)));
        }
      }
      await for (final e in Attachments.file('').parent.list()) {
        if (e is! File) continue;
        final len = await e.length();
        if (e.path.endsWith('.thumb.png')) {
          thumbs += len;
        } else {
          count++;
          bytes += len;
        }
      }
    }
    final backups = await Backups.snapshots();
    all.sort((a, b) => b.$2.size.compareTo(a.$2.size));
    if (mounted) {
      setState(
        () => _usage = (
          attachments: count,
          attachmentBytes: bytes,
          thumbBytes: thumbs,
          backupBytes: backups.fold(0, (a, b) => a + b.size),
          largest: all.take(5).toList(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<WorkspaceStore>();
    final u = _usage;
    final dataBytes = store.exportJson().length;
    String size(int b) => Attachments.formatSize(b);
    return SettingsPage(
      title: 'Storage',
      children: [
        GroupedSection(
          header: 'On this iPhone',
          children: [
            GroupedRow(icon: CupertinoIcons.doc_text, title: 'Notes and tasks', value: size(dataBytes)),
            GroupedRow(
              icon: CupertinoIcons.paperclip,
              title: 'Attachments',
              value: u == null ? '…' : '${u.attachments} · ${size(u.attachmentBytes)}',
            ),
            GroupedRow(icon: CupertinoIcons.photo, title: 'Preview cache', value: u == null ? '…' : size(u.thumbBytes)),
            GroupedRow(
              icon: CupertinoIcons.clock,
              title: 'Automatic backups',
              value: u == null ? '…' : size(u.backupBytes),
            ),
          ],
        ),
        if (u != null && u.largest.isNotEmpty)
          GroupedSection(
            header: 'Largest attachments',
            children: [
              for (final (n, a) in u.largest)
                GroupedRow(
                  icon: CupertinoIcons.doc,
                  title: a.name,
                  value: size(a.size),
                  onTap: () => openNote(context, n),
                ),
            ],
          ),
        GroupedSection(
          header: 'Clean up',
          footer: 'Unused files are attachments no note refers to any more (including notes in Recently Deleted).',
          children: [
            GroupedRow(
              icon: CupertinoIcons.photo_on_rectangle,
              title: 'Clear preview cache',
              onTap: () async {
                await for (final e in Attachments.file('').parent.list()) {
                  if (e is File && e.path.endsWith('.thumb.png')) await e.delete();
                }
                await _measure();
                if (context.mounted) showAppSnackBar(context, 'Preview cache cleared');
              },
            ),
            GroupedRow(
              icon: CupertinoIcons.trash_slash,
              title: 'Remove unused files',
              onTap: () async {
                await Attachments.collectGarbage(store.referencedAttachments);
                await _measure();
                if (context.mounted) showAppSnackBar(context, 'Unused files removed');
              },
            ),
            GroupedRow(
              icon: CupertinoIcons.trash,
              title: 'Empty Recently Deleted',
              value: '${store.trashedNotes.length}',
              destructive: true,
              onTap: store.trashedNotes.isEmpty
                  ? null
                  : () async {
                      final ok = await confirmDestructive(
                        context,
                        title: 'Delete ${store.trashedNotes.length} notes forever?',
                        action: 'Empty Recently Deleted',
                      );
                      if (ok) {
                        store.emptyTrash();
                        await _measure();
                      }
                    },
            ),
          ],
        ),
      ],
    );
  }
}

class Attachment {
  Attachment(this.name, this.size);
  final String name;
  final int size;
}

// ---------------------------------------------------------------------------
// Export & Backup
// ---------------------------------------------------------------------------

Future<void> _share(BuildContext context, Future<String> Function() make, String what) async {
  showAppSnackBar(context, 'Preparing $what…');
  try {
    final path = await make();
    final shared = await NativeBridge.share(paths: [path]);
    if (!shared && !NativeBridge.isIOS && context.mounted) showAppSnackBar(context, 'Saved to $path');
  } catch (_) {
    if (context.mounted) showAppSnackBar(context, 'Couldn\'t create the $what');
  }
}

class ExportPage extends StatelessWidget {
  const ExportPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.read<WorkspaceStore>();
    return SettingsPage(
      title: 'Export',
      children: [
        GroupedSection(
          footer:
              'Creates a zip of Markdown files, organised in folders like your collections, with attachments. '
              'Open it in any text editor or import it into another app. Locked notes are listed without their content.',
          children: [
            GroupedRow(
              icon: CupertinoIcons.square_arrow_up,
              title: 'Export all notes as Markdown',
              onTap: () => _share(context, () => Backups.exportMarkdownZip(store), 'export'),
            ),
          ],
        ),
        GroupedSection(
          header: 'Notes Plus',
          footer:
              'HTML creates a small website of your notes — an index by collection and a page per note, with images '
              'and attachments — that opens in any browser. To save a single note as a PDF, open it and choose '
              'Export as PDF from the ⋯ menu.',
          children: [
            GroupedRow(
              icon: CupertinoIcons.globe,
              title: 'Export all notes as HTML',
              trailing: const PlusBadge(),
              onTap: () async {
                if (!await requirePlus(context, PlusFeature.export) || !context.mounted) return;
                await _share(context, () => exportHtmlZip(store), 'export');
              },
            ),
          ],
        ),
      ],
    );
  }
}

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  List<({File file, DateTime date, int size})> _snapshots = [];

  @override
  void initState() {
    super.initState();
    Backups.snapshots().then((s) => mounted ? setState(() => _snapshots = s) : null);
  }

  Future<bool> _confirmRestore(String from) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(
          'Your current notes and tasks will be replaced with $from. A copy of the current state is kept first.',
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsStore>();
    final store = context.read<WorkspaceStore>();
    return SettingsPage(
      title: 'Backup',
      children: [
        GroupedSection(
          header: 'Backup file',
          footer:
              'A complete copy of your notes, tasks and attachments that you can save to Files or another place '
              'you trust. Locked notes stay encrypted inside it.',
          children: [
            GroupedRow(
              icon: CupertinoIcons.archivebox,
              title: 'Back up now',
              onTap: () => _share(context, () => Backups.createBackupZip(store), 'backup'),
            ),
            GroupedRow(
              icon: CupertinoIcons.arrow_counterclockwise,
              title: 'Restore from file…',
              onTap: () async {
                final files = await FilePicker.pickFiles(type: FileType.any);
                final path = files.isEmpty ? null : files.first.path;
                if (path == null || !context.mounted || !await _confirmRestore('the backup')) return;
                final err = await Backups.restoreBackupFile(store, path);
                if (context.mounted) showAppSnackBar(context, err ?? 'Backup restored');
              },
            ),
          ],
        ),
        GroupedSection(
          header: 'Automatic backups',
          footer: 'Once a day, a copy of your notes and tasks is kept on this iPhone (the last 7 days).',
          children: [
            SwitchRow(
              icon: CupertinoIcons.clock,
              title: 'Daily backups',
              value: s.autoBackup,
              onChanged: (v) => s.setCustomization(autoBackup: v),
            ),
            for (final b in _snapshots)
              GroupedRow(
                icon: CupertinoIcons.calendar,
                title: Fmt.longDate(b.date),
                value: Attachments.formatSize(b.size),
                onTap: () async {
                  if (!await _confirmRestore('the backup from ${Fmt.shortDate(b.date)}')) return;
                  final ok = await Backups.restoreSnapshot(store, b.file);
                  if (context.mounted) {
                    showAppSnackBar(context, ok ? 'Backup restored' : 'This backup couldn\'t be read');
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}
