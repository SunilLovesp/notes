import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/haptics.dart';
import '../../navigation.dart';
import '../../theme/app_colors.dart';
import '../collections/collections_screen.dart';
import '../home/home_screen.dart';
import '../notes/notes_screen.dart';
import '../settings/settings_screen.dart';
import '../tasks/tasks_screen.dart';

/// The shell's tab controller, for switching tabs from outside the widget tree (links from
/// widgets, Siri and notifications).
CupertinoTabController? activeTabController;

enum AppTab {
  home('Home', CupertinoIcons.house, CupertinoIcons.house_fill),
  notes('Notes', CupertinoIcons.doc_text, CupertinoIcons.doc_text_fill),
  tasks('Tasks', CupertinoIcons.checkmark_circle, CupertinoIcons.checkmark_circle_fill),
  collections('Collections', CupertinoIcons.square_stack_3d_up, CupertinoIcons.square_stack_3d_up_fill),
  settings('Settings', CupertinoIcons.gear, CupertinoIcons.gear_solid);

  const AppTab(this.label, this.icon, this.activeIcon);
  final String label;
  final IconData icon;
  final IconData activeIcon;

  Widget get screen => switch (this) {
    AppTab.home => const HomeScreen(),
    AppTab.notes => const NotesScreen(),
    AppTab.tasks => const TasksScreen(),
    AppTab.collections => const CollectionsScreen(),
    AppTab.settings => const SettingsScreen(),
  };
}

/// Lets tab screens adjust shared chrome, e.g. hide the quick-create button during multi-select.
class ShellChrome extends ChangeNotifier {
  bool _fabHidden = false;
  bool get fabHidden => _fabHidden;
  set fabHidden(bool v) {
    if (v == _fabHidden) return;
    _fabHidden = v;
    notifyListeners();
  }
}

/// Root of the signed-in app: native tab bar, one navigation stack per tab,
/// and a floating quick-create button available on every tab.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _controller = CupertinoTabController();
  final _chrome = ShellChrome();
  final _navigatorKeys = [for (final _ in AppTab.values) GlobalKey<NavigatorState>()];
  int _lastIndex = 0;

  @override
  void initState() {
    super.initState();
    activeTabController = _controller;
    _controller.addListener(() {
      if (_controller.index != _lastIndex) {
        Haptics.selection();
        _lastIndex = _controller.index;
      }
    });
  }

  @override
  void dispose() {
    if (activeTabController == _controller) activeTabController = null;
    _controller.dispose();
    _chrome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _controller),
        ChangeNotifierProvider.value(value: _chrome),
      ],
      child: Stack(
        children: [
          CupertinoTabScaffold(
            controller: _controller,
            backgroundColor: c.background,
            tabBar: CupertinoTabBar(
              backgroundColor: c.background.withValues(alpha: 0.88),
              activeColor: c.accent,
              inactiveColor: c.inkTertiary,
              iconSize: 25,
              border: Border(top: BorderSide(color: c.separator, width: 0.5)),
              onTap: (i) {
                // Tapping the active tab returns to the top of its stack, as on iOS.
                if (i == _lastIndex) {
                  _navigatorKeys[i].currentState?.popUntil((r) => r.isFirst);
                }
              },
              items: [
                for (final t in AppTab.values)
                  BottomNavigationBarItem(
                    icon: Icon(t.icon),
                    activeIcon: Icon(t.activeIcon),
                    label: t.label,
                    tooltip: '',
                  ),
              ],
            ),
            tabBuilder: (context, i) =>
                CupertinoTabView(navigatorKey: _navigatorKeys[i], builder: (_) => AppTab.values[i].screen),
          ),
          Positioned(
            right: 20,
            bottom: bottomInset + 50 + 16,
            child: ListenableBuilder(
              listenable: _chrome,
              builder: (context, child) {
                final hidden = keyboardOpen || _chrome.fabHidden;
                return IgnorePointer(
                  ignoring: hidden,
                  child: AnimatedSlide(
                    offset: hidden ? const Offset(0, 2) : Offset.zero,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: hidden ? 0 : 1,
                      duration: const Duration(milliseconds: 200),
                      child: child,
                    ),
                  ),
                );
              },
              child: const _QuickCreateButton(),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickCreateButton extends StatefulWidget {
  const _QuickCreateButton();

  @override
  State<_QuickCreateButton> createState() => _QuickCreateButtonState();
}

class _QuickCreateButtonState extends State<_QuickCreateButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final onAccent = Theme.of(context).colorScheme.onPrimary;
    return Semantics(
      button: true,
      label: 'Create',
      hint: 'Create a note, task, collection or start from a template',
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: () => showQuickCreate(context),
        onLongPress: () {
          // Long-press jumps straight to a new note.
          setState(() => _down = false);
          Haptics.medium();
          createAndOpenNote(context);
        },
        child: AnimatedScale(
          scale: _down ? 0.9 : 1,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: c.accent,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(color: c.accent.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8)),
                BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 4, offset: const Offset(0, 1)),
              ],
            ),
            child: Icon(CupertinoIcons.add, color: onAccent, size: 28),
          ),
        ),
      ),
    );
  }
}
