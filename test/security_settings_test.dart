import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/app_providers.dart';
import 'package:notes/core/log.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/security/authenticator.dart';
import 'package:notes/security/note_crypto.dart';
import 'package:notes/security/note_lock.dart';
import 'package:notes/security/secure_store.dart';
import 'package:notes/services/backup.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:notes/theme/app_colors.dart';
import 'package:notes/widgets/items.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('encryption', () {
    test('round trip, random nonces, wrong key and tampering fail', () {
      final key = NoteCrypto.newKey();
      final a = NoteCrypto.encrypt('secret plan', key);
      expect(NoteCrypto.decrypt(a, key), 'secret plan');
      expect(NoteCrypto.encrypt('secret plan', key), isNot(a), reason: 'fresh nonce each time');
      expect(() => NoteCrypto.decrypt(a, NoteCrypto.newKey()), throwsA(anything));
      final bytes = base64Decode(a)..[20] ^= 1;
      expect(() => NoteCrypto.decrypt(base64Encode(bytes), key), throwsA(anything));
    });

    test('recovery key text round-trips', () {
      final key = NoteCrypto.newKey();
      final text = NoteCrypto.formatRecoveryKey(key);
      expect(text, contains('-'));
      expect(NoteCrypto.parseRecoveryKey(text), key);
      expect(NoteCrypto.parseRecoveryKey(text.replaceAll('-', ' ')), key);
      expect(NoteCrypto.parseRecoveryKey('not a key'), isNull);
    });
  });

  group('locked notes', () {
    test('locked content never reaches storage in plain text; edits are re-encrypted', () {
      final storage = MemoryWorkspaceStorage();
      final w = WorkspaceStore(storage);
      final key = NoteCrypto.newKey();
      final n = w.createNote(title: 'Bank', body: 'PIN 4321');
      w.lockNote(n, key);
      w.flush();
      expect(storage.data, isNot(contains('4321')));
      expect(n.sealed, isTrue);
      expect(n.body, isEmpty);
      expect(n.preview, isEmpty);
      expect(w.search('4321').notes, isEmpty);

      expect(w.unsealNote(n, NoteCrypto.newKey()), isFalse, reason: 'wrong key');
      expect(w.unsealNote(n, key), isTrue);
      expect(n.blocks.single.text.text, 'PIN 4321');
      // Edit while open: what's saved is encrypted, and contains the edit.
      w.updateNote(n, blocks: parseMarkdown('PIN 9999'));
      w.flush();
      expect(storage.data, isNot(contains('9999')));
      w.sealAll();
      expect(n.sealed, isTrue);
      final reloaded = WorkspaceStore(storage).note(n.id)!;
      expect(WorkspaceStore(storage).unsealNote(reloaded, key), isTrue);
      expect(reloaded.blocks.single.text.text, 'PIN 9999');
    });

    test('attachments in locked notes are kept; remove lock restores normal saving', () {
      final w = WorkspaceStore(MemoryWorkspaceStorage());
      final key = NoteCrypto.newKey();
      final n = w.createNote(title: 'Scan');
      n.replaceContent([Block(type: BlockType.file, file: 'abc.pdf', fileName: 'Passport.pdf')]);
      w.lockNote(n, key);
      expect(n.blocks, isEmpty);
      expect(w.referencedAttachments, contains('abc.pdf'));
      expect(jsonEncode(n.toJson()), isNot(contains('Passport')));
      w.unsealNote(n, key);
      w.removeLock(n);
      expect(n.locked, isFalse);
      expect(jsonEncode(n.toJson()), contains('Passport'));
    });

    test('lock service: verification, cancel, and recovery on another device', () async {
      final w = WorkspaceStore(MemoryWorkspaceStorage());
      final auth = FakeAuthenticator();
      final phone = NoteLockService(secure: MemorySecureStore(), auth: auth);
      final n = w.createNote(title: 'Diary', body: 'dear diary');
      expect(await phone.lock(w, n), isNull);
      expect(auth.calls, 1);
      auth.result = AuthResult.cancelled;
      expect(await phone.open(w, n), '');
      expect(n.sealed, isTrue);
      auth.result = AuthResult.ok;
      expect(await phone.open(w, n), isNull);
      expect(n.blocks.single.text.text, 'dear diary');
      w.sealAll();

      final recovery = (await phone.recoveryKey()).key!;
      final tablet = NoteLockService(secure: MemorySecureStore(), auth: auth);
      expect(await tablet.open(w, n), contains('recovery key'));
      expect(
        await tablet.importRecoveryKey(w, NoteCrypto.formatRecoveryKey(NoteCrypto.newKey())),
        contains('doesn\'t open'),
      );
      expect(await tablet.importRecoveryKey(w, recovery), isNull);
      expect(await tablet.open(w, n), isNull);
    });
  });

  test('logs never include error messages', () {
    final lines = <String>[];
    final original = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => lines.add(m ?? '');
    logError('Failed to load', const FormatException('unexpected token in: "my secret note"'));
    debugPrint = original;
    expect(lines.single, 'Failed to load (FormatException)');
  });

  group('backups and export', () {
    test('restore validates first; good backups replace everything', () {
      final w = WorkspaceStore(MemoryWorkspaceStorage());
      w.createNote(title: 'Current');
      expect(w.restoreFromJson('{not json'), isFalse);
      expect(w.notes.single.title, 'Current');
      final other = WorkspaceStore(MemoryWorkspaceStorage())..createNote(title: 'From backup');
      expect(w.restoreFromJson(other.exportJson()), isTrue);
      expect(w.notes.map((n) => n.title), ['From backup']);
    });

    test('Markdown export: folders, tags, and locked notes without content', () async {
      final w = WorkspaceStore(MemoryWorkspaceStorage());
      final work = w.createCollection(name: 'Work');
      final n = w.createNote(title: 'Plan', body: '# Goals\n- Ship', collectionId: work.id);
      w.setNoteTags(n, [w.createTag('q1').id]);
      final locked = w.createNote(title: 'Secret', body: 'hidden text');
      w.lockNote(locked, NoteCrypto.newKey());
      final path = await Backups.exportMarkdownZip(w);
      final zip = ZipDecoder().decodeBytes(await File(path).readAsBytes());
      final plan = utf8.decode(zip.find('Work/Plan.md')!.content);
      expect(plan, contains('# Goals'));
      expect(plan, contains('#q1'));
      final secret = utf8.decode(zip.find('Secret.md')!.content);
      expect(secret, contains('locked'));
      expect(secret, isNot(contains('hidden text')));
    });
  });

  test('customisation preferences persist', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    SettingsStore(p)
      ..setCustomization(
        tone: ThemeTone.sepia,
        font: EditorFont.serif,
        size: EditorSize.large,
        markdownShortcuts: false,
      )
      ..setSecurity(appLock: true, lockAfter: 5);
    final r = SettingsStore(p);
    expect(
      [r.tone, r.editorFont, r.editorSize, r.markdownShortcuts, r.appLockEnabled, r.lockAfterMinutes],
      [ThemeTone.sepia, EditorFont.serif, EditorSize.large, false, true, 5],
    );
  });

  group('screens', () {
    late WorkspaceStore store;
    late SettingsStore settings;
    late FakeAuthenticator auth;

    Future<void> pump(WidgetTester tester, {Map<String, Object> prefs = const {}, double scale = 1}) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'onboardingComplete': true, ...prefs});
      settings = SettingsStore(await SharedPreferences.getInstance());
      store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      auth = FakeAuthenticator();
      await tester.pumpWidget(
        MultiProvider(
          providers: appProviders(
            settings: settings,
            workspace: store,
            authenticator: auth,
            secure: MemorySecureStore(),
          ),
          child: const NotesApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('app lock: locked at launch, failed attempt stays locked, success unlocks', (tester) async {
      await pump(tester, prefs: {'appLock': true});
      expect(find.text('Notes is locked'), findsOneWidget);
      auth.result = AuthResult.failed;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('Notes is locked'), findsOneWidget);
      expect(find.textContaining('Couldn\'t verify'), findsOneWidget);
      auth.result = AuthResult.ok;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('Notes is locked'), findsNothing);
      expect(find.text('Quick create'), findsOneWidget);
    });

    testWidgets('locked note: needs verification to open, sealed again after closing', (tester) async {
      await pump(tester);
      final ideas = store.notes.firstWhere((n) => n.title == 'Ideas');
      final lockSvc = tester.element(find.byType(NotesApp)).read<NoteLockService>();
      await lockSvc.lock(store, ideas);
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Notes')));
      await tester.pumpAndSettle();
      expect(find.byIcon(CupertinoIcons.lock_fill), findsWidgets);

      auth.result = AuthResult.cancelled;
      await tester.tap(find.descendant(of: find.byType(NoteRow), matching: find.text('Ideas')));
      await tester.pumpAndSettle();
      expect(find.text('Back'), findsNothing, reason: 'cancelled: editor not opened');

      auth.result = AuthResult.ok;
      await tester.tap(find.descendant(of: find.byType(NoteRow), matching: find.text('Ideas')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Weekend trip', findRichText: true), findsWidgets);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(ideas.sealed, isTrue);
    });

    for (final scale in [1.0, 1.8]) {
      testWidgets('every settings page lays out at text scale $scale', (tester) async {
        await pump(tester, scale: scale);
        await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Settings')));
        await tester.pumpAndSettle();
        for (final page in [
          'Notes Plus',
          'Appearance',
          'Themes',
          'App Icon',
          'Typography',
          'Editor',
          'Sorting & Layout',
          'Notifications',
          'Widgets & Siri',
          'Face ID & Locked Notes',
          'Privacy',
          'iCloud Sync',
          'Storage',
          'Export',
          'Backup',
          'About',
        ]) {
          final row = find.text(page).hitTestable();
          for (var i = 0; i < 20 && (row.evaluate().isEmpty || tester.getCenter(row.first).dy > 760); i++) {
            await tester.drag(
              find.byType(CustomScrollView).hitTestable().first,
              const Offset(0, -200),
              warnIfMissed: false,
            );
            await tester.pumpAndSettle();
          }
          await tester.tap(row.first);
          await tester.pumpAndSettle();
          await tester.drag(
            find.byType(CustomScrollView).hitTestable().first,
            const Offset(0, -1500),
            warnIfMissed: false,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: page);
          await tester.tap(find.text('Settings').first);
          await tester.pumpAndSettle();
        }
      });
    }
  });
}
