import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes/app.dart';
import 'package:notes/models/models.dart';
import 'package:notes/services/auth_service.dart';
import 'package:notes/services/reminders.dart';
import 'package:notes/services/sync_service.dart';
import 'package:notes/state/settings_store.dart';
import 'package:notes/state/workspace_storage.dart';
import 'package:notes/state/workspace_store.dart';
import 'package:notes/widgets/items.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime day(int offset) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day).add(Duration(days: offset));
}

void main() {
  group('task store', () {
    late WorkspaceStore w;
    late NoopReminderScheduler reminders;

    setUp(() {
      w = WorkspaceStore(MemoryWorkspaceStorage());
      reminders = NoopReminderScheduler();
      w.reminders = reminders;
    });

    test('views and counts', () {
      final overdue = w.createTask(title: 'overdue', due: day(-2));
      final today = w.createTask(title: 'today', due: day(0));
      final upcoming = w.createTask(title: 'upcoming', due: day(3));
      final someday = w.createTask(title: 'someday');
      final done = w.createTask(title: 'done', due: day(0));
      w.toggleTask(done);
      expect(w.tasksFor(TaskView.today), [today]);
      expect(w.tasksFor(TaskView.upcoming), [upcoming]);
      expect(w.tasksFor(TaskView.overdue), [overdue]);
      expect(w.tasksFor(TaskView.completed), [done]);
      expect(w.tasksFor(TaskView.all), [overdue, today, upcoming, someday, done]);
      expect([for (final v in TaskView.values) w.countFor(v)], [1, 1, 1, 1, 4]);
    });

    test('sorting and filtering', () {
      final cat = w.createCategory(name: 'Errands');
      final col = w.createCollection(name: 'Home');
      final note = w.createNote(title: 'Plan');
      final a = w.createTask(title: 'b low', priority: TaskPriority.low, categoryId: cat.id);
      final b = w.createTask(title: 'a urgent', priority: TaskPriority.urgent, collectionId: col.id);
      final c = w.createTask(title: 'c high', priority: TaskPriority.high, noteIds: [note.id]);
      expect(w.tasksFor(TaskView.all, sort: TaskSort.priority), [b, c, a]);
      expect(w.tasksFor(TaskView.all, sort: TaskSort.title), [b, a, c]);
      expect(w.tasksFor(TaskView.all, sort: TaskSort.created), [c, b, a]);
      expect(w.tasksFor(TaskView.all, filter: TaskFilter(priorities: {TaskPriority.urgent, TaskPriority.high})), [
        b,
        c,
      ]);
      expect(w.tasksFor(TaskView.all, filter: TaskFilter(categoryId: cat.id)), [a]);
      expect(w.tasksFor(TaskView.all, filter: TaskFilter(collectionId: col.id)), [b]);
      expect(w.tasksFor(TaskView.all, filter: const TaskFilter(linkedToNotes: true)), [c]);
    });

    test('subtasks persist and copies are independent', () {
      final storage = MemoryWorkspaceStorage();
      final s = WorkspaceStore(storage);
      final t = s.createTask(
        title: 'Trip',
        subtasks: [
          Subtask(title: 'Book'),
          Subtask(title: 'Pack'),
        ],
      );
      s.toggleSubtask(t, t.subtasks.first);
      expect(t.subtasksDone, 1);
      final draft = t.copy()..subtasks.first.title = 'Changed';
      expect(t.subtasks.first.title, 'Book', reason: 'editing a draft must not touch the original');
      t.assignFrom(draft);
      expect(t.subtasks.first.title, 'Changed');
      s.flush();
      final reloaded = WorkspaceStore(storage).task(t.id)!;
      expect(reloaded.subtasks.map((x) => (x.title, x.done)), [('Changed', true), ('Pack', false)]);
    });

    test('delete and clear completed can be undone', () {
      final a = w.createTask(title: 'a');
      final b = w.createTask(title: 'b');
      var undo = w.deleteTask(a);
      expect(w.tasks, [b]);
      undo();
      expect(w.tasks, [a, b]);
      w.toggleTask(b);
      undo = w.clearCompleted();
      expect(w.tasks, [a]);
      undo();
      expect(w.tasks, contains(b));
    });

    test('note links, including cleanup when a note is permanently deleted', () {
      final n = w.createNote(title: 'Spec');
      final t = w.createTask(title: 'Review');
      w.linkTaskToNote(t, n.id);
      expect(w.tasksLinkedTo(n.id), [t]);
      expect(w.linkedNotes(t), [n]);
      w.trashNotes([n]);
      expect(w.linkedNotes(t), isEmpty, reason: 'deleted notes are hidden');
      w.restoreNotes([n]);
      w.deleteNotesPermanently([n]);
      expect(t.noteIds, isEmpty);
    });

    test('categories: defaults once, delete clears tasks and can be undone', () {
      w.ensureDefaultCategories();
      expect(w.categories.map((c) => c.name), ['Errands', 'Calls', 'Home', 'Health', 'Finance', 'Learning']);
      final calls = w.categories[1];
      final t = w.createTask(title: 'Call mom', categoryId: calls.id);
      final undo = w.deleteCategory(calls);
      expect(t.categoryId, isNull);
      w.ensureDefaultCategories();
      expect(w.categories.map((c) => c.name), isNot(contains('Calls')));
      undo();
      expect(t.categoryId, calls.id);
    });

    test('reminders are scheduled only for open tasks with a future time', () {
      final soon = DateTime.now().add(const Duration(hours: 2));
      final t = w.createTask(title: 'Call', reminder: soon);
      final past = w.createTask(title: 'Old', reminder: DateTime.now().subtract(const Duration(hours: 1)));
      expect(reminders.scheduled.keys, ['task:${t.id}']);
      w.toggleTask(t);
      expect(reminders.scheduled, isEmpty);
      w.toggleTask(t);
      expect(reminders.scheduled.keys, ['task:${t.id}']);
      w.deleteTask(t);
      expect(reminders.scheduled, isEmpty);
      expect(reminders.scheduled.containsKey('task:${past.id}'), isFalse);
      expect(notificationIdFor('abc'), notificationIdFor('abc'));
      expect(notificationIdFor('abc'), isNonNegative);
    });
  });

  group('tasks UI', () {
    late WorkspaceStore store;

    Future<void> pump(WidgetTester tester, {double scale = 1}) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'onboardingComplete': true});
      final prefs = await SharedPreferences.getInstance();
      store = WorkspaceStore(MemoryWorkspaceStorage())..seedStarterContent();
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
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Tasks')));
      await tester.pumpAndSettle();
    }

    testWidgets('views, quick add, overdue banner and swipe to complete', (tester) async {
      await pump(tester);
      store.createTask(title: 'Late report', due: day(-1));
      await tester.pumpAndSettle();
      expect(find.text('Water the plants'), findsOneWidget);
      expect(find.text('1 overdue task'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Add a task for today'), 'Pay rent');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final rent = store.tasks.firstWhere((t) => t.title == 'Pay rent');
      expect(rent.due, day(0));

      await tester.tap(find.text('1 overdue task'));
      await tester.pumpAndSettle();
      expect(find.text('Late report'), findsOneWidget);
      expect(find.text('Water the plants'), findsNothing);

      await tester.tap(find.bySemanticsLabel(RegExp('^Upcoming')));
      await tester.pumpAndSettle();
      expect(find.text('Buy groceries'), findsOneWidget);
      expect(find.text('0/3'), findsOneWidget);

      await tester.drag(find.text('Buy groceries'), const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(store.tasks.firstWhere((t) => t.title == 'Buy groceries').done, isTrue);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('task editor: subtasks, priority, category, link; unsaved changes are protected', (tester) async {
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('New task'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'What needs to be done?'), 'Plan offsite');
      await tester.enterText(find.widgetWithText(TextField, 'Add subtask'), 'Pick venue');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Add subtask'), 'Send invites');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();

      Future<void> tapChip(String label) async {
        final sheetList = find
            .descendant(of: find.byKey(const Key('task-sheet-list')), matching: find.byType(Scrollable))
            .first;
        await tester.scrollUntilVisible(find.text(label), 150, scrollable: sheetList);
        final f = find.text(label).last;
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tapChip('Urgent');
      await tapChip('📞 Calls');
      await tapChip('Link a note');
      await tester.tap(find.text('Q1 planning').last);
      await tester.pumpAndSettle();

      // Cancel with changes asks first; "Keep Editing" keeps the sheet open.
      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();
      expect(find.text('You have unsaved changes'), findsOneWidget);
      await tester.tap(find.text('Keep Editing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add').first);
      await tester.pumpAndSettle();

      final t = store.tasks.firstWhere((t) => t.title == 'Plan offsite');
      expect(t.subtasks.map((s) => s.title), ['Pick venue', 'Send invites']);
      expect(t.priority, TaskPriority.urgent);
      expect(store.category(t.categoryId)?.name, 'Calls');
      expect(store.linkedNotes(t).map((n) => n.title), ['Q1 planning']);
      expect(t.due, day(0), reason: 'created from the Today view');

      // Editing then discarding leaves the task untouched.
      await tester.tap(find.text('Plan offsite'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Plan offsite'), 'Renamed');
      await tester.pump();
      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(t.title, 'Plan offsite');
    });

    testWidgets('a note shows its linked tasks', (tester) async {
      await pump(tester);
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text('Notes')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NoteRow), matching: find.text('Q1 planning')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Linked tasks'));
      await tester.pumpAndSettle();
      expect(find.text('Prepare team sync agenda'), findsOneWidget);
      expect(find.text('Review this week\'s priorities'), findsOneWidget);
    });

    for (final scale in [1.0, 1.8]) {
      testWidgets('tasks views and editor lay out at text scale $scale', (tester) async {
        await pump(tester, scale: scale);
        store.createTask(title: 'Late', due: day(-1), priority: TaskPriority.urgent);
        await tester.pumpAndSettle();
        for (final v in TaskView.values) {
          final chip = find.bySemanticsLabel(RegExp('^${v.label}'));
          await tester.ensureVisible(chip.first);
          await tester.tap(chip.first);
          await tester.pumpAndSettle();
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '${v.label} view');
          await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.bySemanticsLabel(RegExp('^All')).first);
        await tester.pumpAndSettle();
        final target = find.text('Prepare team sync agenda');
        await tester.scrollUntilVisible(target, 200, scrollable: find.byType(Scrollable).first);
        await tester.tap(target);
        await tester.pumpAndSettle();
        for (var i = 0; i < 6; i++) {
          await tester.drag(find.byType(Scrollable).last, const Offset(0, -400), warnIfMissed: false);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: 'task editor');
      });
    }
  });
}
