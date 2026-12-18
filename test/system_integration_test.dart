import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/app_providers.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/features/notes/note_editor_screen.dart';
import 'package:notes/features/shell/app_shell.dart';
import 'package:notes/navigation.dart';
import 'package:notes/security/authenticator.dart';
import 'package:notes/security/secure_store.dart';
import 'package:notes/services/attachments.dart';
import 'package:notes/services/system_integration.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('widget snapshot', () {
    late WorkspaceStore store;
    final now = DateTime(2026, 5, 13, 10);

    setUp(() {
      store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      store.tasks.clear();
    });

    test('recent unlocked notes, with titles for Siri; locked notes never included', () {
      final secret = store.notes.first;
      store.lockNote(secret, Uint8List(32));
      final s = buildWidgetSnapshot(store, appLocked: false, hideContent: false, now: now);
      final ids = [for (final n in s['notes'] as List) (n as Map)['id']];
      final titleIds = [for (final n in s['titles'] as List) (n as Map)['id']];
      expect(ids, isNotEmpty);
      expect(ids, isNot(contains(secret.id)));
      expect(titleIds, isNot(contains(secret.id)));
      expect(jsonEncode(s), isNot(contains(secret.title)));
    });

    test('tasks: overdue and the next week; done only if completed today', () {
      final overdue = store.createTask(title: 'Overdue', due: now.subtract(const Duration(days: 2)));
      final today = store.createTask(title: 'Today', due: now);
      final soon = store.createTask(title: 'Soon', due: now.add(const Duration(days: 5)));
      store.createTask(title: 'Far', due: now.add(const Duration(days: 30)));
      store.createTask(title: 'Someday');
      final doneToday = store.createTask(title: 'Done today', due: now)
        ..done = true
        ..completedAt = now;
      store.createTask(title: 'Done before', due: now.subtract(const Duration(days: 3)))
        ..done = true
        ..completedAt = now.subtract(const Duration(days: 3));
      final s = buildWidgetSnapshot(store, appLocked: false, hideContent: false, now: now);
      final titles = [for (final t in s['tasks'] as List) (t as Map)['title']];
      expect(titles, [overdue.title, today.title, doneToday.title, soon.title]);
    });

    test('App Lock or hidden content: no notes, tasks or titles at all', () {
      store.createTask(title: 'Private errand', due: now);
      for (final (locked, hidden) in [(true, false), (false, true)]) {
        final s = buildWidgetSnapshot(store, appLocked: locked, hideContent: hidden, now: now);
        expect(s['notes'], isEmpty);
        expect(s['tasks'], isEmpty);
        expect(s['titles'], isEmpty);
        expect(jsonEncode(s), isNot(contains('Private errand')));
      }
    });

    test('published to the shared container only when it changes', () async {
      final dir = await Directory.systemTemp.createTemp('group');
      addTearDown(() => dir.delete(recursive: true));
      final integration = SystemIntegration(
        store: store,
        containerPath: dir.path,
        isAppLocked: () => false,
        hideContent: () => false,
      );
      await integration.publish();
      final file = File('${dir.path}/widgets/snapshot.json');
      final first = jsonDecode(file.readAsStringSync()) as Map;
      expect(first['generated'], isA<int>());
      expect(first['notes'], isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await integration.publish();
      expect((jsonDecode(file.readAsStringSync()) as Map)['generated'], first['generated'], reason: 'unchanged');
      store.createNote(title: 'Brand new');
      await integration.publish();
      expect(file.readAsStringSync(), contains('Brand new'));
    });
  });

  group('inbox from the Share extension, widgets and Siri', () {
    late Directory root;
    late Directory inbox;
    late WorkspaceStore store;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('inbox-test');
      await Attachments.init('${root.path}/support');
      inbox = Directory('${root.path}/group/inbox');
      await Directory('${inbox.path}/files').create(recursive: true);
      store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
    });
    tearDown(() => root.delete(recursive: true));

    void put(String name, Map<String, Object?> item) =>
        File('${inbox.path}/$name.json').writeAsStringSync(jsonEncode(item));

    test('shared text, link and files become a note; the file is moved into attachments', () async {
      final pdf = File('${inbox.path}/files/abc-Contract.pdf')..writeAsBytesSync(List.filled(2048, 7));
      put('1', {
        'kind': 'note',
        'title': 'From Safari',
        'text': 'Remember to read this\n- point one',
        'url': 'https://example.com/article',
        'files': [
          {'path': 'files/abc-Contract.pdf', 'name': 'Contract.pdf', 'kind': 'file'},
        ],
      });
      final r = await importInboxFrom(store, inbox);
      expect(r.notes, 1);
      expect(r.message, 'Added 1 note');
      final n = store.notes.firstWhere((n) => n.title == 'From Safari');
      expect(n.blocks.map((b) => b.type), [BlockType.paragraph, BlockType.bulleted, BlockType.link, BlockType.file]);
      expect(n.blocks[2].url, 'https://example.com/article');
      final file = n.blocks.last;
      expect(file.fileName, 'Contract.pdf');
      expect(file.fileSize, 2048);
      expect(Attachments.exists(file.file), isTrue);
      expect(pdf.existsSync(), isFalse, reason: 'moved, not copied');
      expect(inbox.listSync().whereType<File>(), isEmpty);
    });

    test('a shared link alone is titled by its site', () async {
      put('1', {'kind': 'note', 'title': '', 'text': '', 'url': 'https://www.apple.com/iphone/', 'files': []});
      await importInboxFrom(store, inbox);
      expect(store.notes.any((n) => n.title == 'www.apple.com'), isTrue);
    });

    test('tasks from Siri, and widget check-offs, in order', () async {
      final due = DateTime(2026, 6, 1, 9);
      put('1', {'kind': 'task', 'title': 'Buy stamps', 'due': due.millisecondsSinceEpoch});
      final r1 = await importInboxFrom(store, inbox);
      final t = store.tasks.firstWhere((t) => t.title == 'Buy stamps');
      expect(t.due, due);
      expect(r1.message, 'Added 1 task');

      put('2', {'kind': 'setTaskDone', 'id': t.id, 'done': true});
      put('3', {'kind': 'setTaskDone', 'id': t.id, 'done': false});
      put('4', {'kind': 'setTaskDone', 'id': t.id, 'done': true});
      final r2 = await importInboxFrom(store, inbox);
      expect(t.done, isTrue);
      expect(r2.checkedOff, 3);
      expect(r2.message, isNull, reason: 'check-offs are quiet');
    });

    test('an item that arrives during an import is picked up by the same import', () async {
      final integration = SystemIntegration(
        store: store,
        containerPath: '${root.path}/group',
        isAppLocked: () => false,
        hideContent: () => false,
      );
      put('1', {'kind': 'note', 'title': 'First', 'text': '', 'files': []});
      final first = integration.importInbox();
      put('2', {'kind': 'note', 'title': 'Arrived meanwhile', 'text': '', 'files': []});
      expect((await integration.importInbox()).isEmpty, isTrue, reason: 'folded into the running import');
      final r = await first;
      expect(r.notes, 2);
      expect(store.notes.any((n) => n.title == 'Arrived meanwhile'), isTrue);
    });

    test('an unreadable item is set aside, not lost, and doesn\'t block the rest', () async {
      File('${inbox.path}/1.json').writeAsStringSync('{not json');
      put('2', {'kind': 'note', 'title': 'Still imported', 'text': '', 'files': []});
      final r = await importInboxFrom(store, inbox);
      expect(r.notes, 1);
      expect(File('${inbox.path}/failed/1.json').existsSync(), isTrue);
    });
  });

  group('links', () {
    test('parse', () {
      const s = 'com.sunillovesp.notes://';
      expect(AppLink.parse('${s}new-note'), const AppLink(AppLinkKind.newNote));
      expect(AppLink.parse('${s}new-task'), const AppLink(AppLinkKind.newTask));
      expect(AppLink.parse('${s}note/abc'), const AppLink(AppLinkKind.note, 'abc'));
      expect(AppLink.parse('${s}task/t1'), const AppLink(AppLinkKind.task, 't1'));
      expect(AppLink.parse('${s}search?q=garden%20plan'), const AppLink(AppLinkKind.search, 'garden plan'));
      expect(AppLink.parse('${s}tasks'), const AppLink(AppLinkKind.tasks));
      expect(AppLink.parse('${s}note'), isNull);
      expect(AppLink.parse('https://example.com/note/abc'), isNull);
      expect(AppLink.parse('${s}unknown'), isNull);
    });

    late WorkspaceStore store;
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'onboardingComplete': true});
      final settings = SettingsStore(await SharedPreferences.getInstance());
      store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      await tester.pumpWidget(
        MultiProvider(
          providers: appProviders(
            settings: settings,
            workspace: store,
            secure: MemorySecureStore(),
            authenticator: FakeAuthenticator(),
          ),
          child: const NotesApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('open a note, start a new one, and jump to Tasks', (tester) async {
      await pump(tester);
      final note = store.notesByRecent.last;
      openAppLink(AppLink(AppLinkKind.note, note.id));
      await tester.pumpAndSettle();
      expect(tester.widget<NoteEditorScreen>(find.byType(NoteEditorScreen)).noteId, note.id);

      openAppLink(const AppLink(AppLinkKind.tasks));
      await tester.pumpAndSettle();
      expect(find.byType(NoteEditorScreen), findsNothing);
      expect(activeTabController!.index, AppTab.tasks.index);

      final before = store.notes.length;
      openAppLink(const AppLink(AppLinkKind.newNote));
      await tester.pumpAndSettle();
      expect(store.notes.length, before + 1);
      expect(find.byType(NoteEditorScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(store.notes.length, before, reason: 'an untouched new note is discarded');

      openAppLink(const AppLink(AppLinkKind.note, 'missing'));
      await tester.pumpAndSettle();
      expect(find.text('That note isn\'t available any more'), findsOneWidget);
    });
  });
}
