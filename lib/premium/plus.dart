import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/log.dart';
import '../services/native_bridge.dart';
import '../state/settings_store.dart';

/// Notes Plus: optional extras. Writing, reading, editing, organising, searching, syncing,
/// security, Markdown export and backups are always free — and nothing a user created is ever
/// locked away if Plus ends.
enum PlusFeature {
  themes('More themes', 'Sepia, Paper and Slate tones and extra accent colours', CupertinoIcons.paintbrush),
  appIcons('App icons', 'Choose an alternate icon for your Home Screen', CupertinoIcons.app),
  templates('Advanced templates', 'Planners, trackers and saving your own templates', CupertinoIcons.square_on_square),
  versionHistory('Version history', 'Browse and restore earlier versions of a note', CupertinoIcons.clock),
  widgets(
    'Home widgets',
    'Writing stats, a week agenda and rediscovered notes on Home',
    CupertinoIcons.square_grid_2x2,
  ),
  export('Advanced export', 'Export notes as PDF and your workspace as a website', CupertinoIcons.doc_richtext),
  fonts('Note fonts', 'Serif, classic, humanist and mono fonts for your notes', CupertinoIcons.textformat),
  smartLists('Smart lists', 'Save searches like tag:work is:open as lists', CupertinoIcons.line_horizontal_3_decrease);

  const PlusFeature(this.title, this.description, this.icon);
  final String title;
  final String description;
  final IconData icon;
}

const plusProductIds = [
  'com.sunillovesp.notes.plus.yearly',
  'com.sunillovesp.notes.plus.monthly',
  'com.sunillovesp.notes.plus.lifetime',
];

/// Plus-only appearance choices fall back to free defaults when Plus isn't active, without
/// forgetting the user's choice (it comes back if they resubscribe or restore).
extension PlusAppearance on SettingsStore {
  EditorFont effectiveFont(bool isPlus) => isPlus || !editorFont.plus ? editorFont : EditorFont.system;
}

class PlusProduct {
  const PlusProduct({required this.id, required this.title, required this.price, required this.period, this.trial});
  final String id;
  final String title;
  final String price;

  /// month, year or lifetime.
  final String period;

  /// e.g. "1 week" free trial.
  final String? trial;
}

/// Where purchases come from (StoreKit 2 on iOS; a fake in tests).
abstract class StoreBackend {
  Future<List<PlusProduct>> products(List<String> ids);

  /// purchased, pending, cancelled or failed.
  Future<String> purchase(String id);
  Future<List<({String id, DateTime? expires})>> entitlements();
  Future<List<({String id, DateTime? expires})>> restore();
  set onChanged(VoidCallback callback);
}

class NativeStoreBackend implements StoreBackend {
  static List<({String id, DateTime? expires})> _decode(List? list) => [
    for (final e in list ?? const [])
      (
        id: (e as Map)['id'] as String,
        expires: e['expires'] == null ? null : DateTime.fromMillisecondsSinceEpoch((e['expires'] as num).toInt()),
      ),
  ];

  @override
  Future<List<PlusProduct>> products(List<String> ids) async {
    final list = await NativeBridge.storeProducts(ids);
    return [
      for (final p in list ?? const [])
        PlusProduct(
          id: (p as Map)['id'] as String,
          title: p['title'] as String? ?? '',
          price: p['price'] as String? ?? '',
          period: p['period'] as String? ?? 'lifetime',
          trial: p['trial'] as String?,
        ),
    ];
  }

  @override
  Future<String> purchase(String id) async => await NativeBridge.storePurchase(id) ?? 'failed';

  @override
  Future<List<({String id, DateTime? expires})>> entitlements() async =>
      _decode(await NativeBridge.storeEntitlements());

  @override
  Future<List<({String id, DateTime? expires})>> restore() async => _decode(await NativeBridge.storeRestore());

  @override
  set onChanged(VoidCallback callback) => NativeBridge.onEntitlementsChanged = callback;
}

/// The developer unlock exists only in debug builds, or builds made with
/// `--dart-define=NOTES_PLUS_DEV_UNLOCK=true` (for testing release builds on a device before
/// the products exist in App Store Connect). It's never available in App Store builds.
const devUnlockAvailable = kDebugMode || bool.fromEnvironment('NOTES_PLUS_DEV_UNLOCK');

/// Tracks whether Notes Plus is active.
class PlusStore extends ChangeNotifier {
  PlusStore(this._prefs, this._backend) {
    _cachedUntil = DateTime.tryParse(_prefs.getString('plus.until') ?? '');
    _lifetime = _prefs.getBool('plus.lifetime') ?? false;
    _debugUnlock = devUnlockAvailable && (_prefs.getBool('plus.debug') ?? false);
    _backend.onChanged = refresh;
  }

  final SharedPreferences _prefs;
  final StoreBackend _backend;

  bool _lifetime = false;
  DateTime? _cachedUntil;
  bool _debugUnlock = false;
  List<PlusProduct> products = [];
  bool productsUnavailable = false;
  bool busy = false;

  /// Offline launches keep Plus until the cached expiry plus a short grace period.
  static const _grace = Duration(days: 3);

  bool get isPlus =>
      _debugUnlock || _lifetime || (_cachedUntil != null && DateTime.now().isBefore(_cachedUntil!.add(_grace)));

  bool get debugUnlocked => _debugUnlock;

  String? get planLabel {
    if (_debugUnlock) return 'Developer unlock';
    if (_lifetime) return 'Lifetime';
    if (_cachedUntil != null && isPlus) {
      final d = _cachedUntil!;
      return 'Subscription · current period ends ${d.month}/${d.day}/${d.year}';
    }
    return null;
  }

  void _apply(List<({String id, DateTime? expires})> active) {
    final plus = active.where((e) => plusProductIds.contains(e.id)).toList();
    _lifetime = plus.any((e) => e.expires == null);
    final expiries = plus.map((e) => e.expires).whereType<DateTime>().toList()..sort();
    _cachedUntil = expiries.isEmpty ? null : expiries.last;
    _prefs.setBool('plus.lifetime', _lifetime);
    if (_cachedUntil == null) {
      _prefs.remove('plus.until');
    } else {
      _prefs.setString('plus.until', _cachedUntil!.toIso8601String());
    }
    notifyListeners();
  }

  /// Checks the App Store for current purchases. Keeps the cached state if offline.
  Future<void> refresh() async {
    try {
      _apply(await _backend.entitlements());
    } catch (e) {
      logError('Could not check Plus status', e);
    }
  }

  Future<void> loadProducts() async {
    try {
      products = await _backend.products(plusProductIds);
      products.sort((a, b) => plusProductIds.indexOf(a.id).compareTo(plusProductIds.indexOf(b.id)));
      productsUnavailable = products.isEmpty;
    } catch (_) {
      productsUnavailable = true;
    }
    notifyListeners();
  }

  /// Returns a message to show, or null on success.
  Future<String?> buy(PlusProduct p) async {
    busy = true;
    notifyListeners();
    try {
      final r = await _backend.purchase(p.id);
      await refresh();
      return switch (r) {
        'purchased' => null,
        'pending' => 'Your purchase is waiting for approval.',
        'cancelled' => '',
        _ => 'The purchase didn\'t go through. You haven\'t been charged.',
      };
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<String> restore() async {
    busy = true;
    notifyListeners();
    try {
      _apply(await _backend.restore());
      return isPlus ? 'Notes Plus restored.' : 'No previous purchases were found for this Apple Account.';
    } catch (_) {
      return 'Couldn\'t reach the App Store. Try again later.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Debug builds only: unlock Plus without a purchase, to try the features.
  void setDebugUnlock(bool on) {
    if (!devUnlockAvailable) return;
    _debugUnlock = on;
    _prefs.setBool('plus.debug', on);
    notifyListeners();
  }
}

/// For tests.
class FakeStoreBackend implements StoreBackend {
  final owned = <({String id, DateTime? expires})>[];
  String nextResult = 'purchased';
  bool offline = false;
  VoidCallback? _changed;

  @override
  Future<List<PlusProduct>> products(List<String> ids) async => const [
    PlusProduct(
      id: 'com.sunillovesp.notes.plus.yearly',
      title: 'Yearly',
      price: '\$19.99',
      period: 'year',
      trial: '1 week',
    ),
    PlusProduct(id: 'com.sunillovesp.notes.plus.monthly', title: 'Monthly', price: '\$2.99', period: 'month'),
    PlusProduct(id: 'com.sunillovesp.notes.plus.lifetime', title: 'Lifetime', price: '\$39.99', period: 'lifetime'),
  ];

  @override
  Future<String> purchase(String id) async {
    if (nextResult == 'purchased') {
      owned.add((id: id, expires: id.endsWith('lifetime') ? null : DateTime.now().add(const Duration(days: 365))));
    }
    return nextResult;
  }

  @override
  Future<List<({String id, DateTime? expires})>> entitlements() async {
    if (offline) throw Exception('offline');
    return owned;
  }

  @override
  Future<List<({String id, DateTime? expires})>> restore() => entitlements();

  @override
  set onChanged(VoidCallback callback) => _changed = callback;

  void simulateExternalChange() => _changed?.call();
}
