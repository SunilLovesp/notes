import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/app_providers.dart';
import 'package:notes/premium/plus.dart';
import 'package:notes/security/authenticator.dart';
import 'package:notes/security/secure_store.dart';
import 'package:notes/editor/block.dart';
import 'package:notes/features/search/search_engine.dart';
import 'package:notes/models/models.dart';
import 'package:notes/services/reminders.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/templates.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:notes/widgets/items.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Drags the visible page until [f] can be tapped (above the tab bar).
Future<void> scrollTo(WidgetTester tester, Finder f) async {
  for (var i = 0; i < 25; i++) {
    final hit = f.hitTestable();
    if (hit.evaluate().isNotEmpty && tester.getCenter(hit.first).dy < 760) return;
    await tester.drag(find.byType(CustomScrollView).hitTestable().first, const Offset(0, -250), warnIfMissed: false);
    await tester.pumpAndSettle();
  }
}

DateTime day(int offset) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day).add(Duration(days: offset));
}

void main() {
  group('search', () {
    test('query parsing', () {
      final q = SearchQuery.parse('budget tag:work folder:"deep work" type:task is:fav #urgent "exact phrase" foo:bar');
      expect(q.terms, ['budget', 'exact phrase', 'foo:bar']);
      expect(q.tags, ['work', 'urgent']);
      expect(q.folders, ['deep work']);
      expect(q.types, {SearchType.task});
      expect(q.isFlags, {'favorite'});
      expect(SearchQuery.parse('   ').isEmpty, isTrue);
    });

    late WorkspaceStore w;
    late Collection projects, client;
    late Note plan, recipe;
    setUp(() {
      w = WorkspaceStore(MemoryWorkspaceStorage());
      projects = w.createCollection(name: 'Projects');
      client = w.createCollection(name: 'Client A', parentId: projects.id);
      plan = w.createNote(title: 'Launch plan', body: 'Budget and timeline for launch', collectionId: client.id)
        ..pinned = true;
      recipe = w.createNote(title: 'Pasta', body: 'Garlic, budget friendly')..favorite = true;
      w.setNoteTags(plan, [w.createTag('Work').id]);
      w.createTask(title: 'Pay budget invoice', collectionId: projects.id);
    });

    test('titles, contents, tags, folders, tasks, templates', () {
      final e = SearchEngine(w);
      final r = e.run(SearchQuery.parse('budget'));
      expect(r.notes.map((h) => h.note), [plan, recipe]);
      expect(r.tasks.map((t) => t.title), ['Pay budget invoice']);
      expect(r.notes.first.snippet.toLowerCase(), contains('budget'));
      expect(e.run(SearchQuery.parse('tag:work')).notes.map((h) => h.note), [plan]);
      expect(e.run(SearchQuery.parse('budget folder:projects')).notes.map((h) => h.note), [
        plan,
      ], reason: 'folder: includes sub-folders');
      expect(e.run(SearchQuery.parse('budget type:task')).notes, isEmpty);
      expect(e.run(SearchQuery.parse('is:pinned')).notes.map((h) => h.note), [plan]);
      expect(e.run(SearchQuery.parse('is:favorite')).notes.map((h) => h.note), [recipe]);
      expect(e.run(SearchQuery.parse('client')).folders, [client]);
      expect(e.run(SearchQuery.parse('wor')).tags.map((t) => t.name), ['Work']);
      expect(e.run(SearchQuery.parse('journal')).templates.map((t) => t.name), ['Daily Journal']);
    });

    test('UI filters: type, pinned, favorite and date', () {
      final e = SearchEngine(w);
      expect(e.run(SearchQuery.parse('budget'), const SearchOptions(types: {SearchType.task})).notes, isEmpty);
      expect(e.run(SearchQuery.parse('budget'), const SearchOptions(pinned: true)).notes.length, 1);
      expect(e.run(SearchQuery.parse(''), const SearchOptions(favorite: true)).notes.map((h) => h.note), [recipe]);
      recipe.updatedAt = DateTime.now().subtract(const Duration(days: 20));
      expect(e.run(SearchQuery.parse('budget'), const SearchOptions(date: DateRange.week)).notes.map((h) => h.note), [
        plan,
      ]);
    });

    test('suggestions', () {
      final e = SearchEngine(w);
      expect(e.suggestions('tag:wo'), ['tag:Work']);
      expect(e.suggestions('budget fol'), contains('folder:'));
      expect(e.suggestions('is:p'), ['is:pinned']);
      expect(e.suggestions('#w'), ['tag:Work']);
      expect(e.suggestions('folder:cli'), ['folder:"Client A"']);
    });
  });

  group('tags', () {
    test('create dedupes, rename detects clashes, merge and delete undo', () {
      final w = WorkspaceStore(MemoryWorkspaceStorage());
      final work = w.createTag('Work');
      expect(w.createTag('#work'), same(work));
      final job = w.createTag('job');
      final n1 = w.createNote(title: '1')..tagIds.add(job.id);
      final n2 = w.createNote(title: '2')..tagIds.addAll([job.id, work.id]);
      expect(w.renameTag(job, 'WORK'), same(work), reason: 'clash returns the existing tag');
      expect(job.name, 'job');
      final undo = w.mergeTags([job, work], work);
      expect(w.tags, [work]);
      expect(n1.tagIds, [work.id]);
      expect(n2.tagIds, [work.id]);
      undo();
      expect(w.tags.map((t) => t.name), containsAll(['Work', 'job']));
      expect(n1.tagIds, [job.id]);
      final undoDelete = w.deleteTag(work);
      expect(n2.tagIds, [job.id]);
      undoDelete();
      expect(n2.tagIds, containsAll([job.id, work.id]));
    });

    test('duplicate detection, duplicated notes keep tags, persistence', () {
      final storage = MemoryWorkspaceStorage();
      final w = WorkspaceStore(storage);
      w.tags.addAll([Tag(name: 'Read-later'), Tag(name: 'read later'), Tag(name: 'Ideas')]);
      expect(w.duplicateTagGroups.single.map((t) => t.name), ['Read-later', 'read later']);
      final n = w.createNote(title: 'x');
      w.setNoteTags(n, [w.tags.last.id]);
      expect(w.duplicateNotes([n]).single.tagIds, [w.tags.last.id]);
      w.flush();
      final r = WorkspaceStore(storage);
      expect(r.tags.length, 3);
      expect(r.note(n.id)!.tagIds, [w.tags.last.id]);
    });
  });

  group('templates', () {
    test('gallery has the ten built-ins', () {
      expect(builtInTemplates.map((t) => t.name), [
        'Daily Journal',
        'Meeting Notes',
        'Project Planner',
        'Weekly Planner',
        'Shopping List',
        'Reading List',
        'Study Notes',
        'Travel Planner',
        'Habit Tracker',
        'Idea Capture',
      ]);
      expect(builtInTemplates.every((t) => t.blocks.isNotEmpty), isTrue);
    });

    test('using a template copies blocks, fills the date and leaves the template untouched', () {
      final w = WorkspaceStore(MemoryWorkspaceStorage());
      final journal = builtInTemplates.first;
      final before = journal.blocks.map((b) => b.toJson().toString()).toList();
      final n = w.createFromTemplate(journal);
      expect(n.title, startsWith('Journal · '));
      expect(n.title, isNot(contains('{{date}}')));
      expect(n.blocks.first.type, BlockType.date);
      expect(n.blocks.first.date, isNotNull);
      expect(n.blocks.map((b) => b.id).toSet().intersection(journal.blocks.map((b) => b.id).toSet()), isEmpty);
      n.blocks[1].text = n.blocks[1].text;
      expect(journal.blocks.map((b) => b.toJson().toString()).toList(), before);
    });

    test('custom templates are saved, used, persisted and deleted with undo', () {
      final storage = MemoryWorkspaceStorage();
      final w = WorkspaceStore(storage);
      final src = w.createNote(title: 'Standup {{date}}', body: '## Yesterday\n- \n## Today\n- ');
      final t = w.saveAsTemplate(src, name: 'Standup', emoji: '🧍');
      final n = w.createFromTemplate(t);
      expect(n.title, isNot(contains('{{date}}')));
      expect(n.blocks.map((b) => b.type), src.blocks.map((b) => b.type));
      w.flush();
      expect(WorkspaceStore(storage).customTemplates.single.name, 'Standup');
      final undo = w.deleteTemplate(t);
      expect(w.customTemplates, isEmpty);
      undo();
      expect(w.customTemplates, [t]);
    });
  });

  group('reminders', () {
    test('repeat rules', () {
      final fri = DateTime(2026, 12, 18, 9);
      expect(RepeatRule.weekdays.next(fri), DateTime(2026, 12, 21, 9));
      expect(RepeatRule.daily.next(fri), DateTime(2026, 12, 19, 9));
      expect(RepeatRule.weekly.next(fri), DateTime(2026, 12, 25, 9));
      expect(RepeatRule.monthly.next(DateTime(2027, 1, 31, 8)), DateTime(2027, 2, 28, 8));
      expect(RepeatRule.yearly.next(DateTime(2028, 2, 29)), DateTime(2029, 2, 28));
      final r = Reminder(
        key: 'note:x',
        title: 't',
        body: '',
        when: DateTime(2020, 1, 1, 9),
        repeat: RepeatRule.daily,
        isTask: false,
      );
      expect(r.nextFire!.isAfter(DateTime.now()), isTrue);
      expect(Reminder(key: 'k', title: 't', body: '', when: DateTime(2020), isTask: false).nextFire, isNull);
    });

    test('note reminders follow the note; repeating tasks advance; notification completion', () {
      final w = WorkspaceStore(MemoryWorkspaceStorage());
      final noop = NoopReminderScheduler();
      w.reminders = noop;
      final n = w.createNote(title: 'Review');
      w.setNoteReminder(n, DateTime.now().add(const Duration(hours: 1)), repeat: RepeatRule.weekly);
      expect(noop.scheduled['note:${n.id}']?.repeat, RepeatRule.weekly);
      w.setArchived([n], true);
      expect(noop.scheduled.containsKey('note:${n.id}'), isFalse);
      w.setArchived([n], false);
      expect(noop.scheduled.containsKey('note:${n.id}'), isTrue);

      final t = w.createTask(
        title: 'Water plants',
        due: day(0),
        reminder: day(0).add(const Duration(hours: 23)),
        repeat: RepeatRule.daily,
        subtasks: [Subtask(title: 'Fern', done: true)],
      );
      final next = w.toggleTask(t);
      expect(t.done, isFalse, reason: 'repeating tasks stay open');
      expect(t.due, day(1));
      expect(next, day(1));
      expect(t.subtasks.single.done, isFalse);

      final once = w.createTask(title: 'Call', reminder: DateTime.now().add(const Duration(hours: 2)));
      w.completeFromNotification('task:${once.id}');
      expect(once.done, isTrue);
      expect(noop.scheduled.containsKey('task:${once.id}'), isFalse);
    });

    test('payloads carry key and text; old bare ids still work', () {
      expect(decodePayload('{"k":"note:1","t":"Title","b":"Body"}'), (key: 'note:1', title: 'Title', body: 'Body'));
      expect(decodePayload('abc')?.key, 'task:abc');
    });
  });

  group('screens', () {
    late WorkspaceStore store;
    late SettingsStore settings;

    Future<void> pump(WidgetTester tester, {double scale = 1}) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'onboardingComplete': true});
      settings = SettingsStore(await SharedPreferences.getInstance());
      store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
      final q1 = store.notes.firstWhere((n) => n.title == 'Q1 planning');
      store.setNoteTags(q1, [store.createTag('work').id, store.createTag('planning').id]);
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

    testWidgets('global search: operators, highlighting, recent searches', (tester) async {
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(CupertinoSearchTextField), 'tag:wo');
      await tester.pumpAndSettle();
      await tester.tap(find.text('tag:work'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Q1 planning', findRichText: true), findsWidgets);
      expect(find.text('1 result'), findsOneWidget);

      await tester.enterText(find.byType(CupertinoSearchTextField), 'ship');
      await tester.pumpAndSettle();
      // The snippet "…Ship the redesign…" is highlighted.
      final rich = tester
          .widgetList<RichText>(find.byType(RichText))
          .where((r) => r.text.toPlainText().contains('Ship'));
      expect(rich, isNotEmpty);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(settings.recentSearches.first, 'ship');
    });

    testWidgets('tags from the editor; manager merge on rename clash', (tester) async {
      await pump(tester);
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Notes')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NoteRow), matching: find.text('Ideas')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Add tags'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(CupertinoTextField), 'someday');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create "#someday"'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      final ideas = store.notes.firstWhere((n) => n.title == 'Ideas');
      expect(store.tagsOf(ideas).map((t) => t.name), ['someday']);
      expect(find.text('#someday'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tags…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manage'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('someday'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(CupertinoTextField).last, 'Work');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('#work already exists'), findsOneWidget);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      expect(store.tagsOf(ideas).map((t) => t.name), ['work']);
      expect(store.tagNamed('someday'), isNull);
    });

    testWidgets('template gallery: preview and use', (tester) async {
      await pump(tester);
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Settings')));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Templates'));
      await tester.tap(find.text('Templates'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Habit Tracker'));
      await tester.tap(find.text('Habit Tracker'));
      await tester.pumpAndSettle();
      expect(find.text('Exercise'), findsOneWidget, reason: 'preview renders the table');
      // Habit Tracker is an advanced (Plus) template: previewing is free, using it asks for Plus.
      await tester.tap(find.text('Use template'));
      await tester.pumpAndSettle();
      expect(find.text('Not now'), findsOneWidget, reason: 'paywall shown');
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(store.notes.any((n) => n.title.startsWith('Habits · week of')), isFalse);

      tester.element(find.byType(NotesApp)).read<PlusStore>().setDebugUnlock(true);
      await tester.tap(find.text('Habit Tracker'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use template'));
      await tester.pumpAndSettle();
      expect(store.notes.any((n) => n.title.startsWith('Habits · week of')), isTrue);
    });

    testWidgets('note reminder sheet and notification settings', (tester) async {
      await pump(tester);
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Notes')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NoteRow), matching: find.text('Ideas')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remind me…'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Tomorrow ·'));
      await tester.pump();
      await tester.tap(find.text('Every week'));
      await tester.pump();
      await tester.tap(find.text('Save reminder'));
      await tester.pumpAndSettle();
      final ideas = store.notes.firstWhere((n) => n.title == 'Ideas');
      expect(ideas.reminder, day(1).add(const Duration(hours: 9)));
      expect(ideas.reminderRepeat, RepeatRule.weekly);
      expect(find.textContaining('every week'), findsOneWidget);

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Settings')));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Notifications'));
      await tester.tap(find.text('Notifications').hitTestable());
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Snooze for'));
      await tester.tap(find.text('Snooze for'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 minutes'));
      await tester.pumpAndSettle();
      expect(settings.snoozeMinutes, 30);
    });

    testWidgets('recording fails gracefully where the microphone bridge is unavailable', (tester) async {
      await pump(tester);
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Notes')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NoteRow), matching: find.text('Ideas')));
      await tester.pumpAndSettle();
      final field = find.byType(TextField).at(1);
      await tester.tap(field);
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Insert block'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Audio'), 150, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Audio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record Audio'));
      await tester.pumpAndSettle();
      expect(find.text('Recording isn\'t available here.'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('inserting a block from the toolbar works after the sheet closes', (tester) async {
      // Regression: opening the sheet hid the toolbar, so the insert used a dead context.
      await pump(tester);
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Notes')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NoteRow), matching: find.text('Ideas')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField).at(1));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Insert block'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(CupertinoSearchTextField), 'table');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Table'));
      await tester.pumpAndSettle();
      final ideas = store.notes.firstWhere((n) => n.title == 'Ideas');
      expect(ideas.blocks.map((b) => b.type), contains(BlockType.table));
      await tester.pump(const Duration(seconds: 1));
    });

    for (final scale in [1.0, 1.8]) {
      testWidgets('search, tags and gallery lay out at text scale $scale', (tester) async {
        await pump(tester, scale: scale);
        await tester.tap(find.bySemanticsLabel('Search'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(CupertinoSearchTextField), 'plan');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Settings')));
        await tester.pumpAndSettle();
        await scrollTo(tester, find.text('Tags'));
        await tester.tap(find.text('Tags'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Back').first);
        await tester.pumpAndSettle();
        await scrollTo(tester, find.text('Templates'));
        await tester.tap(find.text('Templates'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, -800));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
