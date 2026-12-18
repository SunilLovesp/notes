import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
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

Future<(SettingsStore, WorkspaceStore)> _pump(WidgetTester tester, {Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final settings = SettingsStore(p);
  final workspace = WorkspaceStore(MemoryWorkspaceStorage());
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: workspace),
        ChangeNotifierProvider(create: (_) => SyncService()),
        Provider(create: (_) => AuthService()),
      ],
      child: const NotesApp(),
    ),
  );
  await tester.pumpAndSettle();
  return (settings, workspace);
}

void main() {
  testWidgets('onboarding as a guest lands on the Home dashboard', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final (settings, workspace) = await _pump(tester);
    expect(find.text('Get started'), findsOneWidget);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as guest'));
    await tester.pumpAndSettle();
    expect(settings.account, AccountKind.guest);

    await tester.enterText(find.byType(TextField).at(0), 'Studio');
    await tester.enterText(find.byType(TextField).at(1), 'Alex Morgan');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, ThemeMode.dark);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start writing'));
    await tester.pumpAndSettle();

    expect(settings.onboardingComplete, isTrue);
    expect(settings.workspaceName, 'Studio');
    expect(find.textContaining('Alex'), findsOneWidget);
    expect(find.text("Today's tasks"), findsOneWidget);
    expect(workspace.notes, isNotEmpty);
  });

  testWidgets('every tab renders', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final (_, workspace) = await _pump(tester, prefs: {'onboardingComplete': true});
    workspace.seedStarterContent();
    await tester.pumpAndSettle();

    for (final label in ['Notes', 'Tasks', 'Collections', 'Settings', 'Home']) {
      await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text(label)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'tab $label threw');
    }
  });

  for (final (scale, layout) in [(1.0, 'list'), (1.6, 'list'), (1.6, 'grid')]) {
    testWidgets('all tabs scroll cleanly at text scale $scale with $layout notes', (tester) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final (_, workspace) = await _pump(
        tester,
        prefs: {'onboardingComplete': true, 'displayName': 'Alex', 'noteLayout': layout},
      );
      workspace.seedStarterContent();
      await tester.pumpAndSettle();

      for (final label in ['Home', 'Notes', 'Tasks', 'Collections', 'Settings']) {
        await tester.tap(find.descendant(of: find.byType(CupertinoTabBar), matching: find.text(label)));
        await tester.pumpAndSettle();
        final scrollable = find.byType(Scrollable).hitTestable().first;
        for (var i = 0; i < 12; i++) {
          await tester.drag(scrollable, const Offset(0, -500), warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$label overflowed at scale $scale');
      }
      expect(find.text('Customize dashboard', skipOffstage: false), findsWidgets);
    });
  }

  test('dashboard customization persists order and visibility', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final s = SettingsStore(p);
    s.reorderSection(DashboardSection.values.indexOf(DashboardSection.activity), 0);
    s.setSectionVisible(DashboardSection.templates, false);

    final reloaded = SettingsStore(p);
    expect(reloaded.dashboardOrder.first, DashboardSection.activity);
    expect(reloaded.visibleSections, isNot(contains(DashboardSection.templates)));
  });

  test('today tasks include overdue and completed-today, search finds content', () async {
    SharedPreferences.setMockInitialValues({});
    final w = WorkspaceStore(MemoryWorkspaceStorage());
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final overdue = w.createTask(title: 'Overdue', due: today.subtract(const Duration(days: 2)));
    final done = w.createTask(title: 'Done', due: today);
    w.toggleTask(done);
    w.createTask(title: 'Later', due: today.add(const Duration(days: 3)));
    w.createNote(title: 'Garden plan', body: 'tomatoes and basil');

    expect(w.todayTasks.map((t) => t.title), ['Overdue', 'Done']);
    expect(w.todayTasks.first, overdue);
    expect(w.search('basil').notes.single.title, 'Garden plan');
  });
}
