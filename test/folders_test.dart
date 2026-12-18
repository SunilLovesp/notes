import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/models/models.dart';
import 'package:notes/services/auth_service.dart';
import 'package:notes/services/sync_service.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:notes/widgets/items.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

WorkspaceStore newStore([MemoryWorkspaceStorage? s]) => WorkspaceStore(s ?? MemoryWorkspaceStorage());

void main() {
  group('folders in the store', () {
    test('default collections are created once, with the Archive last', () {
      final w = newStore()..createCollection(name: 'personal');
      w.ensureDefaultCollections();
      expect(w.rootCollections.map((c) => c.name), [
        'personal',
        'Work',
        'Projects',
        'Ideas',
        'Study',
        'Journal',
        'Archive',
      ]);
      expect(w.rootCollections.last.isArchive, isTrue);
      // Deleted defaults are not recreated; the Archive always comes back.
      w.deleteCollection(w.rootCollections.firstWhere((c) => c.name == 'Study'));
      w.collections.removeWhere((c) => c.isArchive);
      w.ensureDefaultCollections();
      expect(w.rootCollections.map((c) => c.name), isNot(contains('Study')));
      expect(w.archiveCollection, isNotNull);
    });

    test('nesting to any depth, paths and moves without cycles', () {
      final w = newStore();
      final a = w.createCollection(name: 'A');
      final b = w.createCollection(name: 'B', parentId: a.id);
      final c = w.createCollection(name: 'C', parentId: b.id);
      expect(w.pathLabel(c.id), 'A / B / C');
      expect(w.depthOf(c.id), 2);
      expect(w.descendantsOf(a.id), [b, c]);
      expect(w.moveCollection(a, c.id), isFalse, reason: 'cannot move into own descendant');
      expect(w.moveCollection(a, a.id), isFalse);
      expect(w.moveCollection(c, null), isTrue);
      expect(c.parentId, isNull);
      w.ensureDefaultCollections();
      expect(w.moveCollection(b, w.archiveCollection!.id), isFalse, reason: 'nothing nests in the Archive');
      expect(w.moveCollection(w.archiveCollection!, a.id), isFalse);
    });

    test('delete keeping contents moves them up; delete all trashes notes; both undo', () {
      final w = newStore();
      final parent = w.createCollection(name: 'Parent');
      final f = w.createCollection(name: 'F', parentId: parent.id);
      final sub = w.createCollection(name: 'Sub', parentId: f.id);
      final n1 = w.createNote(title: 'n1', collectionId: f.id);
      final n2 = w.createNote(title: 'n2', collectionId: sub.id);
      final t = w.createTask(title: 't', collectionId: sub.id);

      var undo = w.deleteCollection(f);
      expect(w.collection(f.id), isNull);
      expect(w.collection(sub.id), isNull);
      expect([n1.collectionId, n2.collectionId, t.collectionId], everyElement(parent.id));
      undo();
      expect(w.collection(sub.id)?.parentId, f.id);
      expect(n2.collectionId, sub.id);

      undo = w.deleteCollection(f, keepContents: false);
      expect(n1.isTrashed && n2.isTrashed, isTrue);
      expect(w.tasks, isNot(contains(t)));
      undo();
      expect(n1.isTrashed || n2.isTrashed, isFalse);
      expect(w.tasks, contains(t));
      expect(t.collectionId, sub.id);
    });

    test('folder sorting and drag reordering', () {
      final w = newStore();
      final p = w.createCollection(name: 'P');
      final z = w.createCollection(name: 'Zebra', parentId: p.id);
      final a = w.createCollection(name: 'Apple', parentId: p.id);
      final m = w.createCollection(name: 'Mango', parentId: p.id);
      expect(w.childrenOf(p.id), [z, a, m]); // manual = creation order
      w.setFolderSort(p, FolderSort.name);
      expect(w.childrenOf(p.id), [a, m, z]);
      // Reordering a name-sorted folder switches it to manual, keeping the visible order.
      w.reorderCollection(z, a, before: true);
      expect(p.sort, FolderSort.manual);
      expect(w.childrenOf(p.id), [z, a, m]);
      // Dropping between siblings from another parent re-parents.
      final outsider = w.createCollection(name: 'Out');
      w.reorderCollection(outsider, a, before: false);
      expect(w.childrenOf(p.id), [z, a, outsider, m]);
    });

    test('notes: manual order, new notes on top, reorder', () {
      final w = newStore();
      final f = w.createCollection(name: 'F');
      final n1 = w.createNote(title: '1', collectionId: f.id);
      final n2 = w.createNote(title: '2', collectionId: f.id);
      expect(w.notesIn(f.id), [n2, n1]);
      w.reorderNote(n2, n1, before: false);
      expect(w.notesIn(f.id), [n1, n2]);
      w.setFolderSort(f, FolderSort.name);
      expect(w.notesIn(f.id).map((n) => n.title), ['1', '2']);
    });

    test('the Archive collection archives and unarchives notes', () {
      final w = newStore()..ensureDefaultCollections();
      final work = w.rootCollections.firstWhere((c) => c.name == 'Work');
      final n = w.createNote(title: 'Old plan', collectionId: work.id);
      w.moveNotes([n], w.archiveCollection!.id);
      expect(n.archived, isTrue);
      expect(n.collectionId, work.id, reason: 'remembers where it came from');
      expect(w.notesIn(w.archiveCollection!.id), [n]);
      expect(w.notesIn(work.id), isEmpty);
      w.moveNotes([n], work.id);
      expect(n.archived, isFalse);
      expect(w.notesIn(work.id), [n]);
    });

    test('folder search covers sub-folders', () {
      final w = newStore();
      final a = w.createCollection(name: 'Study');
      final b = w.createCollection(name: 'Biology', parentId: a.id);
      w.createNote(title: 'Cells', body: 'mitochondria', collectionId: b.id);
      w.createNote(title: 'Elsewhere', body: 'mitochondria');
      final r = w.searchIn(a.id, 'mito');
      expect(r.notes.map((n) => n.title), ['Cells']);
      expect(w.searchIn(a.id, 'bio').collections, [b]);
    });

    test('folder fields persist', () {
      final storage = MemoryWorkspaceStorage();
      final w = newStore(storage);
      final f = w.createCollection(name: 'F', emoji: '🎓', colorIndex: 7);
      w.toggleCollectionFavorite(f);
      w.setFolderSort(f, FolderSort.edited);
      w.setFolderSort(null, FolderSort.name);
      w.flush();
      final r = newStore(storage);
      final g = r.collection(f.id)!;
      expect([g.favorite, g.sort, g.emoji, g.colorIndex], [true, FolderSort.edited, '🎓', 7]);
      expect(r.rootSort, FolderSort.name);
    });
  });

  group('collections UI', () {
    late WorkspaceStore store;

    Future<void> pump(WidgetTester tester, {double scale = 1}) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'onboardingComplete': true});
      final prefs = await SharedPreferences.getInstance();
      store = newStore()..seedStarterContent();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: SettingsStore(prefs)),
            ChangeNotifierProvider.value(value: store),
            ChangeNotifierProvider(create: (_) => SyncService()),
            Provider(create: (_) => AuthService()),
          ],
          child: const NotesApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Collections')));
      await tester.pumpAndSettle();
    }

    Future<void> longPressDrag(WidgetTester tester, Finder from, Offset to) async {
      final g = await tester.startGesture(tester.getCenter(from), kind: PointerDeviceKind.touch);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      final start = tester.getCenter(from);
      for (var i = 1; i <= 10; i++) {
        await g.moveTo(Offset.lerp(start, to, i / 10)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await tester.pumpAndSettle();
    }

    testWidgets('shows defaults; drag a folder into another; long-press opens the menu', (tester) async {
      await pump(tester);
      for (final name in ['Personal', 'Work', 'Projects', 'Ideas', 'Study', 'Journal', 'Archive']) {
        expect(find.text(name), findsWidgets);
      }
      // Drag "Journal" onto the middle of "Personal".
      await longPressDrag(tester, find.text('Journal').last, tester.getCenter(find.text('Personal').last));
      final journal = store.collections.firstWhere((c) => c.name == 'Journal');
      final personal = store.collections.firstWhere((c) => c.name == 'Personal');
      expect(journal.parentId, personal.id);
      expect(find.text('Undo'), findsOneWidget);
      // Personal was auto-expanded so the moved folder is visible, indented.
      expect(find.text('Journal'), findsWidgets);

      // A long press without moving opens the folder menu; favorite it.
      final g = await tester.startGesture(tester.getCenter(find.text('Work').last));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await g.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to Favorites'));
      await tester.pumpAndSettle();
      expect(find.text('Favorites'), findsOneWidget);
      expect(store.favoriteCollections.map((c) => c.name), ['Work']);
    });

    testWidgets('folder detail: search, sort, delete with undo', (tester) async {
      await pump(tester);
      final work = store.collections.firstWhere((c) => c.name == 'Work');
      store.createCollection(name: 'Meetings', parentId: work.id);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Work').last);
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(NoteRow), matching: find.text('Q1 planning')), findsOneWidget);
      expect(find.text('Meetings'), findsOneWidget);

      await tester.enterText(find.byType(CupertinoSearchTextField), 'risks');
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(NoteRow), matching: find.text('Q1 planning')), findsOneWidget);
      expect(find.text('Meetings'), findsNothing);
      await tester.enterText(find.byType(CupertinoSearchTextField), '');
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel(RegExp('^Sort, ')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name'));
      await tester.pumpAndSettle();
      expect(work.sort, FolderSort.name);

      await tester.tap(find.bySemanticsLabel('Folder options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Folder, Keep Contents'));
      await tester.pumpAndSettle();
      expect(store.collection(work.id), isNull);
      expect(find.text('Folder deleted'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.collection(work.id), isNotNull);
      expect(store.notesIn(work.id).map((n) => n.title), contains('Q1 planning'));
    });

    for (final scale in [1.0, 1.8]) {
      testWidgets('collections screens lay out at text scale $scale', (tester) async {
        await pump(tester, scale: scale);
        var parent = store.collections.firstWhere((c) => c.name == 'Projects');
        store.toggleCollectionFavorite(parent);
        for (var i = 0; i < 4; i++) {
          parent = store.createCollection(name: 'A very long nested folder name $i', parentId: parent.id);
        }
        await tester.pumpAndSettle();
        // Expand the whole Projects chain.
        for (var i = 0; i < 5; i++) {
          final chevrons = find.bySemanticsLabel(RegExp('^Show sub-folders'));
          if (chevrons.evaluate().isEmpty) break;
          await tester.ensureVisible(chevrons.first);
          await tester.pumpAndSettle();
          await tester.tap(chevrons.first);
          await tester.pumpAndSettle();
        }
        final deepest = find.text('A very long nested folder name 3');
        await tester.scrollUntilVisible(deepest, 200, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(deepest.first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
