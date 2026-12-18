import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/models/models.dart';
import 'package:notes/services/auth_service.dart';
import 'package:notes/services/sync_service.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

late MemoryWorkspaceStorage _storage;

Future<WorkspaceStore> _store() async {
  _storage = MemoryWorkspaceStorage();
  return WorkspaceStore(_storage);
}

void main() {
  group('WorkspaceStore notes', () {
    test('trash hides notes and restore brings them back', () async {
      final w = await _store();
      final a = w.createNote(title: 'A');
      final b = w.createNote(title: 'B');
      w.trashNotes([a]);
      expect(w.notesByRecent, [b]);
      expect(w.trashedNotes, [a]);
      expect(w.search('A').notes, isEmpty);
      w.restoreNotes([a]);
      expect(w.notesByRecent, containsAll([a, b]));
      expect(w.trashedNotes, isEmpty);
    });

    test('archive hides notes from lists, pinned and favorites', () async {
      final w = await _store();
      final a = w.createNote(title: 'A')
        ..pinned = true
        ..favorite = true;
      w.setArchived([a], true);
      expect(w.notesByRecent, isEmpty);
      expect(w.pinnedNotes, isEmpty);
      expect(w.favoriteNotes, isEmpty);
      expect(w.archivedNotes, [a]);
      w.setArchived([a], false);
      expect(w.pinnedNotes, [a]);
    });

    test('duplicate copies content but not pin, rename updates title', () async {
      final w = await _store();
      final a = w.createNote(title: 'Plan', body: 'Body', emoji: '🎯')..pinned = true;
      final copy = w.duplicateNotes([a]).single;
      expect(copy.id, isNot(a.id));
      expect(copy.title, 'Plan copy');
      expect(copy.body, 'Body');
      expect(copy.emoji, '🎯');
      expect(copy.pinned, isFalse);
      w.renameNote(copy, 'Plan B');
      expect(w.note(copy.id)!.title, 'Plan B');
    });

    test('bulk pin, favorite and move', () async {
      final w = await _store();
      final col = w.createCollection(name: 'Work');
      final ns = [w.createNote(title: '1'), w.createNote(title: '2')];
      w.setPinned(ns, true);
      w.setFavorite(ns, true);
      w.moveNotes(ns, col.id);
      expect(w.pinnedNotes.length, 2);
      expect(w.favoriteNotes.length, 2);
      expect(w.notesIn(col.id).length, 2);
    });

    test('expired trash is purged on load and survives otherwise', () async {
      final w = await _store();
      final old = w.createNote(title: 'Old');
      final recent = w.createNote(title: 'Recent');
      w.trashNotes([old, recent]);
      old.deletedAt = DateTime.now().subtract(const Duration(days: 31));
      w.flush();
      final reloaded = WorkspaceStore(_storage);
      expect(reloaded.trashedNotes.map((n) => n.title), ['Recent']);
    });

    test('sorting', () async {
      final w = await _store();
      final b = w.createNote(title: 'banana');
      final a = w.createNote(title: 'Apple');
      final notes = [b, a];
      NoteSort.titleAsc.apply(notes);
      expect(notes.map((n) => n.title), ['Apple', 'banana']);
      NoteSort.titleDesc.apply(notes);
      expect(notes.map((n) => n.title), ['banana', 'Apple']);
    });
  });

  testWidgets('select, archive, undo, grid view and restore from Recently Deleted', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'onboardingComplete': true});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsStore(prefs);
    final w = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: w),
          ChangeNotifierProvider(create: (_) => SyncService()),
          Provider(create: (_) => AuthService()),
        ],
        child: const NotesApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Notes')));
    await tester.pumpAndSettle();

    // Enter multi-select from the More menu and select two notes.
    await tester.tap(find.bySemanticsLabel('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select Notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ideas'));
    await tester.tap(find.text('Q1 planning'));
    await tester.pumpAndSettle();
    expect(find.text('2 Selected'), findsWidgets);

    await tester.tap(find.bySemanticsLabel('Archive').last);
    await tester.pumpAndSettle();
    expect(w.archivedNotes.map((n) => n.title), containsAll(['Ideas', 'Q1 planning']));
    expect(find.text('2 notes archived'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(w.archivedNotes, isEmpty);

    // Grid view toggle persists.
    await tester.tap(find.bySemanticsLabel('Show as grid'));
    await tester.pumpAndSettle();
    expect(settings.noteLayout, NoteLayout.grid);
    expect(find.text('Ideas'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Delete then restore from Recently Deleted.
    final ideas = w.notesByRecent.firstWhere((n) => n.title == 'Ideas');
    w.trashNotes([ideas]);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Recently Deleted'), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Recently Deleted'));
    await tester.pumpAndSettle();
    expect(find.text('Ideas'), findsOneWidget);
    await tester.drag(find.text('Ideas'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(w.trashedNotes, isEmpty);
    expect(w.notesByRecent, contains(ideas));
  });
}
