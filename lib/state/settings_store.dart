import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/haptics.dart';
import '../models/models.dart';
import '../security/secure_store.dart';
import '../services/reminders.dart';
import '../theme/app_colors.dart';

enum AccountKind { none, apple, guest }

/// App preferences, account and onboarding state.
/// Typeface for note content.
enum EditorFont {
  system('System', null),
  serif('Serif', 'Charter'),
  classic('Classic', 'Georgia'),
  humanist('Humanist', 'Avenir Next'),
  mono('Mono', 'Menlo');

  const EditorFont(this.label, this.family);
  final String label;
  final String? family;

  /// Every font except the system font is part of Notes Plus.
  bool get plus => this != EditorFont.system;
}

enum EditorSize {
  small('Small', 0.9),
  regular('Default', 1.0),
  large('Large', 1.12),
  extraLarge('Extra large', 1.25);

  const EditorSize(this.label, this.scale);
  final String label;
  final double scale;
}

enum LineSpacing {
  compact('Compact', 1.35),
  regular('Default', 1.5),
  relaxed('Relaxed', 1.7);

  const LineSpacing(this.label, this.height);
  final String label;
  final double height;
}

class SettingsStore extends ChangeNotifier {
  SettingsStore(this._prefs, {this.secure}) {
    _load();
  }

  final SharedPreferences _prefs;
  SharedPreferences get prefs => _prefs;

  /// Keychain for secrets (the Sign in with Apple account id). Null in tests.
  final SecureStore? secure;

  // Security
  bool appLockEnabled = false;
  int lockAfterMinutes = 0;
  bool hideInAppSwitcher = false;

  // Customisation
  ThemeTone tone = ThemeTone.warm;
  EditorFont editorFont = EditorFont.system;
  EditorSize editorSize = EditorSize.regular;
  LineSpacing lineSpacing = LineSpacing.regular;
  bool markdownShortcuts = true;
  bool spellCheck = true;
  bool smartPunctuation = true;
  bool showWordCount = true;

  /// Whether widgets may show note titles, previews and task names.
  bool widgetContent = true;
  TaskView defaultTaskView = TaskView.today;
  TaskSort defaultTaskSort = TaskSort.due;
  bool autoBackup = true;

  ThemeMode themeMode = ThemeMode.system;
  AccentColor accent = AccentColor.sage;
  bool onboardingComplete = false;
  AccountKind account = AccountKind.none;
  String? displayName;
  String? email;
  String? appleUserId;
  String workspaceName = 'My Workspace';
  String workspaceEmoji = '🌿';
  bool iCloudSync = false;
  bool haptics = true;
  List<DashboardSection> dashboardOrder = List.of(DashboardSection.values);
  Set<DashboardSection> hiddenSections = {};
  NoteSort noteSort = NoteSort.modified;

  // Notification preferences. Snooze length and sound are stored under keys the background
  // notification handler also reads.
  bool notificationsEnabled = true;
  bool notificationSound = true;
  int snoozeMinutes = 10;
  int defaultReminderHour = 9;
  int defaultReminderMinute = 0;

  /// Recent global searches, newest first.
  List<String> recentSearches = [];
  NoteLayout noteLayout = NoteLayout.list;

  List<DashboardSection> get visibleSections => dashboardOrder.where((s) => !hiddenSections.contains(s)).toList();

  String get firstName {
    final n = displayName?.trim() ?? '';
    return n.isEmpty ? '' : n.split(RegExp(r'\s+')).first;
  }

  void _load() {
    final p = _prefs;
    themeMode = ThemeMode.values.asNameMap()[p.getString('themeMode')] ?? ThemeMode.system;
    accent = AccentColor.fromName(p.getString('accent'));
    onboardingComplete = p.getBool('onboardingComplete') ?? false;
    account = AccountKind.values.asNameMap()[p.getString('account')] ?? AccountKind.none;
    displayName = p.getString('displayName');
    email = p.getString('email');
    // The Apple account id lives in the Keychain; move it there from older versions.
    final legacyAppleId = p.getString('appleUserId');
    if (legacyAppleId != null && secure != null) {
      secure!.write('apple-user-id', legacyAppleId);
      p.remove('appleUserId');
    }
    appleUserId = secure == null ? legacyAppleId : null;
    appLockEnabled = p.getBool('appLock') ?? false;
    lockAfterMinutes = p.getInt('lockAfter') ?? 0;
    hideInAppSwitcher = p.getBool('hideSwitcher') ?? false;
    tone = ThemeTone.values.asNameMap()[p.getString('tone')] ?? ThemeTone.warm;
    editorFont = EditorFont.values.asNameMap()[p.getString('editorFont')] ?? EditorFont.system;
    editorSize = EditorSize.values.asNameMap()[p.getString('editorSize')] ?? EditorSize.regular;
    lineSpacing = LineSpacing.values.asNameMap()[p.getString('lineSpacing')] ?? LineSpacing.regular;
    markdownShortcuts = p.getBool('mdShortcuts') ?? true;
    spellCheck = p.getBool('spellCheck') ?? true;
    smartPunctuation = p.getBool('smartPunct') ?? true;
    showWordCount = p.getBool('wordCount') ?? true;
    widgetContent = p.getBool('widgetContent') ?? true;
    defaultTaskView = TaskView.values.asNameMap()[p.getString('taskView')] ?? TaskView.today;
    defaultTaskSort = TaskSort.values.asNameMap()[p.getString('taskSort')] ?? TaskSort.due;
    autoBackup = p.getBool('autoBackup') ?? true;
    workspaceName = p.getString('workspaceName') ?? workspaceName;
    workspaceEmoji = p.getString('workspaceEmoji') ?? workspaceEmoji;
    iCloudSync = p.getBool('iCloudSync') ?? false;
    haptics = p.getBool('haptics') ?? true;
    Haptics.enabled = haptics;

    noteSort = NoteSort.values.asNameMap()[p.getString('noteSort')] ?? NoteSort.modified;
    notificationsEnabled = p.getBool('notifEnabled') ?? true;
    notificationSound = p.getBool(prefSound) ?? true;
    snoozeMinutes = p.getInt(prefSnoozeMinutes) ?? 10;
    defaultReminderHour = p.getInt('notifHour') ?? 9;
    defaultReminderMinute = p.getInt('notifMinute') ?? 0;
    recentSearches = p.getStringList('recentSearches') ?? [];
    noteLayout = NoteLayout.values.asNameMap()[p.getString('noteLayout')] ?? NoteLayout.list;

    final order = p.getStringList('dashboardOrder');
    if (order != null) {
      final byName = DashboardSection.values.asNameMap();
      final parsed = order.map((n) => byName[n]).whereType<DashboardSection>().toList();
      // Append sections added in newer versions so they aren't lost.
      for (final s in DashboardSection.values) {
        if (!parsed.contains(s)) parsed.add(s);
      }
      dashboardOrder = parsed;
    }
    final hidden = p.getStringList('hiddenSections') ?? const [];
    final byName = DashboardSection.values.asNameMap();
    hiddenSections = hidden.map((n) => byName[n]).whereType<DashboardSection>().toSet();
  }

  void setThemeMode(ThemeMode m) {
    themeMode = m;
    _prefs.setString('themeMode', m.name);
    notifyListeners();
  }

  void setSecurity({bool? appLock, int? lockAfter, bool? hideSwitcher}) {
    if (appLock != null) _prefs.setBool('appLock', appLockEnabled = appLock);
    if (lockAfter != null) _prefs.setInt('lockAfter', lockAfterMinutes = lockAfter);
    if (hideSwitcher != null) _prefs.setBool('hideSwitcher', hideInAppSwitcher = hideSwitcher);
    notifyListeners();
  }

  void setWidgetContent(bool on) {
    widgetContent = on;
    _prefs.setBool('widgetContent', on);
    notifyListeners();
  }

  void setCustomization({
    ThemeTone? tone,
    EditorFont? font,
    EditorSize? size,
    LineSpacing? spacing,
    bool? markdownShortcuts,
    bool? spellCheck,
    bool? smartPunctuation,
    bool? showWordCount,
    TaskView? taskView,
    TaskSort? taskSort,
    bool? autoBackup,
  }) {
    if (tone != null) _prefs.setString('tone', (this.tone = tone).name);
    if (font != null) _prefs.setString('editorFont', (editorFont = font).name);
    if (size != null) _prefs.setString('editorSize', (editorSize = size).name);
    if (spacing != null) _prefs.setString('lineSpacing', (lineSpacing = spacing).name);
    if (markdownShortcuts != null) _prefs.setBool('mdShortcuts', this.markdownShortcuts = markdownShortcuts);
    if (spellCheck != null) _prefs.setBool('spellCheck', this.spellCheck = spellCheck);
    if (smartPunctuation != null) _prefs.setBool('smartPunct', this.smartPunctuation = smartPunctuation);
    if (showWordCount != null) _prefs.setBool('wordCount', this.showWordCount = showWordCount);
    if (taskView != null) _prefs.setString('taskView', (defaultTaskView = taskView).name);
    if (taskSort != null) _prefs.setString('taskSort', (defaultTaskSort = taskSort).name);
    if (autoBackup != null) _prefs.setBool('autoBackup', this.autoBackup = autoBackup);
    notifyListeners();
  }

  void setAccent(AccentColor a) {
    accent = a;
    _prefs.setString('accent', a.name);
    notifyListeners();
  }

  NotificationPrefs get notificationPrefs =>
      NotificationPrefs(enabled: notificationsEnabled, sound: notificationSound, snoozeMinutes: snoozeMinutes);

  void setNotificationPrefs({bool? enabled, bool? sound, int? snooze, int? hour, int? minute}) {
    if (enabled != null) _prefs.setBool('notifEnabled', notificationsEnabled = enabled);
    if (sound != null) _prefs.setBool(prefSound, notificationSound = sound);
    if (snooze != null) _prefs.setInt(prefSnoozeMinutes, snoozeMinutes = snooze);
    if (hour != null) _prefs.setInt('notifHour', defaultReminderHour = hour);
    if (minute != null) _prefs.setInt('notifMinute', defaultReminderMinute = minute);
    notifyListeners();
  }

  /// The default reminder time on [day].
  DateTime reminderOn(DateTime day) =>
      DateTime(day.year, day.month, day.day, defaultReminderHour, defaultReminderMinute);

  void addRecentSearch(String q) {
    final t = q.trim();
    if (t.isEmpty) return;
    recentSearches = [t, ...recentSearches.where((x) => x.toLowerCase() != t.toLowerCase())].take(10).toList();
    _prefs.setStringList('recentSearches', recentSearches);
    notifyListeners();
  }

  void removeRecentSearch(String q) {
    recentSearches = recentSearches.where((x) => x != q).toList();
    _prefs.setStringList('recentSearches', recentSearches);
    notifyListeners();
  }

  void clearRecentSearches() {
    recentSearches = [];
    _prefs.remove('recentSearches');
    notifyListeners();
  }

  void setNoteSort(NoteSort v) {
    noteSort = v;
    _prefs.setString('noteSort', v.name);
    notifyListeners();
  }

  void setNoteLayout(NoteLayout v) {
    noteLayout = v;
    _prefs.setString('noteLayout', v.name);
    notifyListeners();
  }

  void setHaptics(bool v) {
    haptics = v;
    Haptics.enabled = v;
    _prefs.setBool('haptics', v);
    notifyListeners();
  }

  void setICloudSync(bool v) {
    iCloudSync = v;
    _prefs.setBool('iCloudSync', v);
    notifyListeners();
  }

  void setWorkspace({String? name, String? emoji}) {
    if (name != null && name.trim().isNotEmpty) workspaceName = name.trim();
    if (emoji != null) workspaceEmoji = emoji;
    _prefs.setString('workspaceName', workspaceName);
    _prefs.setString('workspaceEmoji', workspaceEmoji);
    notifyListeners();
  }

  void setDisplayName(String name) {
    displayName = name.trim();
    _prefs.setString('displayName', displayName!);
    notifyListeners();
  }

  void signInWithApple({required String userId, String? name, String? email}) {
    account = AccountKind.apple;
    if (secure != null) {
      secure!.write('apple-user-id', userId);
    } else {
      appleUserId = userId;
    }
    // Apple only returns name and email on the first authorisation, so keep what we have.
    if (name != null && name.trim().isNotEmpty) {
      displayName = name.trim();
      _prefs.setString('displayName', displayName!);
    }
    if (email != null) {
      this.email = email;
      _prefs.setString('email', email);
    }
    _prefs.setString('account', account.name);
    notifyListeners();
  }

  void continueAsGuest() {
    account = AccountKind.guest;
    _prefs.setString('account', account.name);
    notifyListeners();
  }

  void completeOnboarding() {
    onboardingComplete = true;
    _prefs.setBool('onboardingComplete', true);
    notifyListeners();
  }

  /// [newIndex] is the final position after removal (as given by `onReorderItem`).
  void reorderSection(int oldIndex, int newIndex) {
    final s = dashboardOrder.removeAt(oldIndex);
    dashboardOrder.insert(newIndex, s);
    _prefs.setStringList('dashboardOrder', dashboardOrder.map((e) => e.name).toList());
    notifyListeners();
  }

  void setSectionVisible(DashboardSection s, bool visible) {
    visible ? hiddenSections.remove(s) : hiddenSections.add(s);
    _prefs.setStringList('hiddenSections', hiddenSections.map((e) => e.name).toList());
    notifyListeners();
  }

  void resetDashboard() {
    dashboardOrder = List.of(DashboardSection.values);
    hiddenSections = {};
    _prefs.remove('dashboardOrder');
    _prefs.remove('hiddenSections');
    notifyListeners();
  }

  /// Signs out and returns to onboarding. Local workspace data is cleared by the caller.
  Future<void> signOut() async {
    await _prefs.clear();
    themeMode = ThemeMode.system;
    accent = AccentColor.sage;
    onboardingComplete = false;
    account = AccountKind.none;
    displayName = null;
    email = null;
    appleUserId = null;
    workspaceName = 'My Workspace';
    workspaceEmoji = '🌿';
    iCloudSync = false;
    dashboardOrder = List.of(DashboardSection.values);
    hiddenSections = {};
    noteSort = NoteSort.modified;
    noteLayout = NoteLayout.list;
    notifyListeners();
  }
}
