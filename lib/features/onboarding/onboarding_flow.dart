import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../core/haptics.dart';
import '../../services/auth_service.dart';
import '../../sync/sync_engine.dart';
import '../../state/settings_store.dart';
import '../../state/workspace_store.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/appearance_pickers.dart';
import '../../widgets/common.dart';
import '../../widgets/emoji_picker.dart';
import '../../widgets/privacy_points.dart';

enum _Step { welcome, intro, account, workspace, appearance, sync, privacy }

class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({super.key});

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  final _pages = PageController();
  int _index = 0;

  void _go(int i) {
    FocusScope.of(context).unfocus();
    setState(() => _index = i);
    _pages.animateToPage(i, duration: const Duration(milliseconds: 450), curve: Curves.easeInOutCubic);
  }

  void _next() {
    Haptics.light();
    _go(_index + 1);
  }

  void _back() {
    Haptics.selection();
    _go(_index - 1);
  }

  void _finish() {
    Haptics.medium();
    context.read<WorkspaceStore>().seedStarterContent();
    context.read<SettingsStore>().completeOnboarding();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final steps = _Step.values;
    final showChrome = _index > 0;

    return Scaffold(
      backgroundColor: c.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            AnimatedOpacity(
              duration: const Duration(milliseconds: 250),
              opacity: showChrome ? 1 : 0,
              child: IgnorePointer(
                ignoring: !showChrome,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, AppSpace.page, 0),
                  child: Row(
                    children: [
                      Semantics(
                        label: 'Back',
                        button: true,
                        excludeSemantics: true,
                        child: CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(44, 44),
                          onPressed: _index > 0 ? _back : null,
                          child: Icon(CupertinoIcons.chevron_back, color: c.ink),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          label: 'Step $_index of ${steps.length - 1}',
                          excludeSemantics: true,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(end: _index / (steps.length - 1)),
                              duration: const Duration(milliseconds: 450),
                              curve: Curves.easeInOutCubic,
                              builder: (_, v, _) => LinearProgressIndicator(
                                value: v,
                                minHeight: 4,
                                color: c.accent,
                                backgroundColor: c.fill,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 52),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _WelcomePage(onNext: _next),
                  _IntroPage(onNext: _next),
                  _AccountPage(onNext: _next),
                  _WorkspacePage(onNext: _next),
                  _AppearancePage(onNext: _next),
                  _SyncPage(onNext: _next),
                  _PrivacyPage(onFinish: _finish),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared layout for onboarding steps: title, body, and pinned bottom actions.
class _StepLayout extends StatelessWidget {
  const _StepLayout({required this.title, this.subtitle, required this.child, required this.actions});

  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 28, bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(title, style: AppType.title1.copyWith(color: c.ink)),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 8),
                    Text(subtitle!, style: AppType.body.copyWith(color: c.inkSecondary)),
                  ],
                  const SizedBox(height: 28),
                  child,
                ],
              ),
            ),
          ),
          for (final (i, a) in actions.indexed) ...[if (i > 0) const SizedBox(height: 10), a],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

// ---------------- Welcome ----------------

class _WelcomePage extends StatefulWidget {
  const _WelcomePage({required this.onNext});
  final VoidCallback onNext;

  @override
  State<_WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<_WelcomePage> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Widget _stagger(double start, Widget child) {
    final curve = CurvedAnimation(
      parent: _anim,
      curve: Interval(start, (start + 0.55).clamp(0, 1), curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(curve),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(flex: 3),
          _stagger(0, const AppMark(size: 72)),
          const SizedBox(height: 28),
          _stagger(
            0.15,
            Semantics(
              header: true,
              child: Text(
                'A calm place\nfor your thoughts.',
                style: AppType.largeTitle.copyWith(color: c.ink, fontSize: 36),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _stagger(
            0.3,
            Text(
              'Notes, tasks and collections in one quiet, beautifully simple workspace.',
              style: AppType.body.copyWith(color: c.inkSecondary),
            ),
          ),
          const Spacer(flex: 4),
          _stagger(0.45, PrimaryButton(label: 'Get started', onPressed: widget.onNext)),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// The app's mark: stacked rounded "pages" in the accent and sand tones.
class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 64});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          children: [
            Positioned(
              left: size * 0.18,
              top: 0,
              child: Transform.rotate(
                angle: 0.14,
                child: Container(
                  width: size * 0.72,
                  height: size * 0.86,
                  decoration: BoxDecoration(color: c.sand, borderRadius: BorderRadius.circular(size * 0.18)),
                ),
              ),
            ),
            Positioned(
              left: 0,
              bottom: 0,
              child: Container(
                width: size * 0.72,
                height: size * 0.86,
                padding: EdgeInsets.all(size * 0.14),
                decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(size * 0.18)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (final w in [0.9, 0.6, 0.75])
                      Container(
                        margin: EdgeInsets.only(top: size * 0.05),
                        height: size * 0.045,
                        width: size * 0.44 * w,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Introduction ----------------

class _IntroPage extends StatelessWidget {
  const _IntroPage({required this.onNext});
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final features = [
      (CupertinoIcons.doc_text, c.accent, 'Notes', 'Write freely with a focused, distraction-free editor.'),
      (CupertinoIcons.checkmark_circle, c.blue, 'Tasks', 'Plan your day with due dates and reminders.'),
      (CupertinoIcons.square_stack_3d_up, c.sand, 'Collections', 'Keep related notes and tasks together.'),
      (CupertinoIcons.house, c.inkSecondary, 'Your dashboard', 'Everything that matters today, arranged your way.'),
    ];
    return _StepLayout(
      title: 'Everything in one place',
      subtitle: 'A few things you can do here.',
      actions: [PrimaryButton(label: 'Continue', onPressed: onNext)],
      child: Column(
        children: [
          for (final (icon, tint, title, body) in features)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: AppCard(
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: tint.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: tint, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppType.headline.copyWith(color: c.ink)),
                          const SizedBox(height: 2),
                          Text(body, style: AppType.subhead.copyWith(color: c.inkSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- Account ----------------

class _AccountPage extends StatefulWidget {
  const _AccountPage({required this.onNext});
  final VoidCallback onNext;

  @override
  State<_AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<_AccountPage> {
  bool _busy = false;
  String? _error;

  Future<void> _apple() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await context.read<AuthService>().signInWithApple();
      if (!mounted) return;
      context.read<SettingsStore>().signInWithApple(userId: r.userId, name: r.name, email: r.email);
      Haptics.medium();
      widget.onNext();
    } on AuthException catch (e) {
      if (mounted && !e.cancelled) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _guest() {
    context.read<SettingsStore>().continueAsGuest();
    widget.onNext();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _StepLayout(
      title: 'Create your account',
      subtitle: 'Sign in to keep your workspace safe across devices, or try things out as a guest.',
      actions: [
        SizedBox(
          height: 54,
          child: AbsorbPointer(
            absorbing: _busy,
            child: SignInWithAppleButton(
              onPressed: _apple,
              style: dark ? SignInWithAppleButtonStyle.white : SignInWithAppleButtonStyle.black,
              borderRadius: const BorderRadius.all(Radius.circular(14)),
              height: 54,
            ),
          ),
        ),
        SecondaryButton(label: 'Continue as guest', onPressed: _busy ? null : _guest),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Bullet(icon: CupertinoIcons.lock_shield, text: 'Apple never shares your password with us.'),
          _Bullet(icon: CupertinoIcons.envelope_badge, text: 'You can choose to hide your email address.'),
          _Bullet(icon: CupertinoIcons.person_badge_plus, text: 'Guests can sign in later from Settings.'),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: AppCard(
                  color: Theme.of(context).colorScheme.error.withValues(alpha: 0.08),
                  child: Text(_error!, style: AppType.footnote.copyWith(color: Theme.of(context).colorScheme.error)),
                ),
              ),
            ),
          if (_busy)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Center(child: CupertinoActivityIndicator(color: c.inkSecondary)),
            ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: c.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: AppType.callout.copyWith(color: c.ink)),
          ),
        ],
      ),
    );
  }
}

// ---------------- Workspace ----------------

class _WorkspacePage extends StatefulWidget {
  const _WorkspacePage({required this.onNext});
  final VoidCallback onNext;

  @override
  State<_WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<_WorkspacePage> {
  late final SettingsStore _settings = context.read<SettingsStore>();
  late final _name = TextEditingController(text: _settings.displayName ?? '');
  late final _workspace = TextEditingController(text: '');
  late String _emoji = _settings.workspaceEmoji;

  @override
  void initState() {
    super.initState();
    _workspace.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _workspace.dispose();
    super.dispose();
  }

  void _continue() {
    if (_name.text.trim().isNotEmpty) _settings.setDisplayName(_name.text);
    _settings.setWorkspace(name: _workspace.text.trim().isEmpty ? 'My Workspace' : _workspace.text, emoji: _emoji);
    widget.onNext();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final settings = context.watch<SettingsStore>();
    InputDecoration deco(String hint) =>
        InputDecoration(hintText: hint, isCollapsed: true, contentPadding: const EdgeInsets.symmetric(vertical: 4));

    return _StepLayout(
      title: 'Set up your workspace',
      subtitle: 'Give it a name and an icon. You can change these any time.',
      actions: [PrimaryButton(label: 'Continue', onPressed: _continue)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Pressable(
                  semanticLabel: 'Workspace icon $_emoji. Change',
                  onTap: () async {
                    final e = await pickEmoji(context);
                    if (e != null && e.isNotEmpty) setState(() => _emoji = e);
                  },
                  child: Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(16)),
                    child: Text(_emoji, style: const TextStyle(fontSize: 28)),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('WORKSPACE', style: AppType.overline.copyWith(color: c.inkTertiary)),
                      const SizedBox(height: 4),
                      TextField(
                        controller: _workspace,
                        textCapitalization: TextCapitalization.words,
                        style: AppType.title3.copyWith(color: c.ink),
                        decoration: deco('My Workspace'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (settings.account != AccountKind.apple || (settings.displayName ?? '').isEmpty) ...[
            const SizedBox(height: 14),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('YOUR NAME', style: AppType.overline.copyWith(color: c.inkTertiary)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    style: AppType.body.copyWith(color: c.ink),
                    decoration: deco('Optional, for your greeting'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------- Appearance ----------------

class _AppearancePage extends StatelessWidget {
  const _AppearancePage({required this.onNext});
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _StepLayout(
      title: 'Choose your look',
      subtitle: 'Pick an appearance and accent color.',
      actions: [PrimaryButton(label: 'Continue', onPressed: onNext)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ThemeModePicker(),
          const SizedBox(height: 32),
          Text('ACCENT', style: AppType.overline.copyWith(color: c.inkTertiary)),
          const SizedBox(height: 12),
          const AccentPicker(includePlus: false),
        ],
      ),
    );
  }
}

// ---------------- iCloud ----------------

class _SyncPage extends StatelessWidget {
  const _SyncPage({required this.onNext});
  final VoidCallback onNext;

  void _choose(BuildContext context, bool enabled) {
    context.read<SettingsStore>().setICloudSync(enabled);
    context.read<SyncEngine>().setEnabled(enabled);
    onNext();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _StepLayout(
      title: 'Sync with iCloud',
      subtitle: 'Keep your workspace up to date on your iPhone, iPad and Mac.',
      actions: [
        PrimaryButton(
          label: 'Turn on iCloud Sync',
          icon: CupertinoIcons.cloud,
          onPressed: () => _choose(context, true),
        ),
        SecondaryButton(label: 'Not now', onPressed: () => _choose(context, false)),
      ],
      child: Center(
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(color: c.blue.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(CupertinoIcons.cloud, size: 56, color: c.blue),
            ),
            const SizedBox(height: 28),
            _Bullet(
              icon: CupertinoIcons.lock,
              text: 'Uses your private iCloud database, protected by Apple\'s standard iCloud encryption.',
            ),
            _Bullet(icon: CupertinoIcons.wifi_slash, text: 'Works offline and syncs when you\'re back online.'),
            _Bullet(
              icon: CupertinoIcons.gear,
              text: 'Change this any time in Settings. iCloud sync needs to be set up for this app first; until then everything stays on this device.',
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Privacy ----------------

class _PrivacyPage extends StatelessWidget {
  const _PrivacyPage({required this.onFinish});
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    return _StepLayout(
      title: 'Your data stays yours',
      subtitle: 'Privacy is built in, not bolted on.',
      actions: [PrimaryButton(label: 'Start writing', onPressed: onFinish)],
      child: const PrivacyPoints(),
    );
  }
}
