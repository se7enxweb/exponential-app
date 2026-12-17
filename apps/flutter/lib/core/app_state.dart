// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../config/build_info.dart';
import 'api/editorial_rest.dart';
import 'api/errors.dart';
import 'api/models.dart';
import 'api/operations.dart';
import 'api/site_api.dart';
import 'auth/oauth.dart';
import 'auth/session.dart';
import 'http/caching_client.dart';
import 'sites/local_data.dart';
import 'storage/cache_store.dart';

enum AppMode { reader, editor, admin }

/// What the current user may do on the current site (spec 2 and 15).
class Capabilities {
  const Capabilities({
    this.operations = const {},
    this.session,
    this.canEdit = false,
    this.canAdmin = false,
    this.loaded = false,
    this.editorial,
    this.signedUploads = false,
  });

  /// The editorial operations of the site (6.0.15), null when it has none: the app writes with GraphQL then.
  final EditorialCapabilities? editorial;

  /// The media upload operations (signed uploads into drafts) are offered.
  final bool signedUploads;

  final Set<String> operations;
  final SessionInfo? session;
  final bool canEdit;
  final bool canAdmin;
  final bool loaded;

  bool has(String op) => operations.contains(op);
  bool hasSet(String set) => operations.any((o) => o.startsWith('$set.'));
}

/// The state of the whole app: configuration, sites, sessions, settings, local data.
class AppState extends ChangeNotifier {
  AppState({
    required this.config,
    required this.local,
    SecretStore? secrets,
    http.Client? httpClient,
    CacheStore Function(String namespace)? storeFactory,
  })  : secrets = secrets ?? SecretStore.platform(),
        _http = httpClient ?? http.Client(),
        _storeFactory = storeFactory ?? CacheStore.create;

  final CacheStore Function(String namespace) _storeFactory;

  final AppConfig config;
  final LocalData local;
  final SecretStore secrets;
  final http.Client _http;

  final List<SiteEntry> sites = [];
  final Map<String, SiteAuth> _auth = {};
  final Map<String, SiteApi> _api = {};
  final Map<String, Capabilities> _caps = {};
  final Map<String, CacheStore> _stores = {};
  SiteEntry? _current;

  /// The generated build-info file (spec S2).
  BuildInfo buildInfo = BuildInfo.unknown;
  AppMode mode = AppMode.reader;

  // settings (S1)
  ThemeMode themeMode = ThemeMode.system;
  bool highContrast = false;
  Locale? locale;
  double textScale = 1.0;
  int offlineLimitMb = 200;
  bool dataSaver = false;

  SiteEntry? get site => _current;

  Future<void> init() async {
    sites
      ..clear()
      ..addAll(config.sites);
    if (config.allowUserSites) {
      for (final s in local.userSites) {
        try {
          final e = SiteEntry.fromJson(s);
          if (!sites.any((x) => x.id == e.id)) sites.add(e);
        } catch (_) {}
      }
    }
    final t = local.getString('settings.theme');
    themeMode = ThemeMode.values.firstWhere((m) => m.name == t, orElse: () => ThemeMode.system);
    highContrast = local.getBool('settings.highContrast') ?? false;
    final l = local.getString('settings.locale');
    locale = l == null || l.isEmpty ? null : Locale(l);
    textScale = local.getDouble('settings.textScale') ?? 1.0;
    offlineLimitMb = local.getInt('settings.offlineLimitMb') ?? 200;
    dataSaver = local.getBool('settings.dataSaver') ?? false;

    final wanted = local.currentSite ?? config.defaultSite;
    _current = sites.where((s) => s.id == wanted).firstOrNull ?? sites.firstOrNull;
    final m = local.getString('mode.${_current?.id}');
    mode = AppMode.values.firstWhere((x) => x.name == m, orElse: () => AppMode.reader);
    if (_current != null) {
      await authFor(_current!).load();
      unawaited(refreshCapabilities());
    }
    notifyListeners();
  }

  CacheStore storeFor(SiteEntry s) => _stores.putIfAbsent(s.id, () => _storeFactory('site-${s.id}'));

  SiteAuth authFor(SiteEntry s) => _auth.putIfAbsent(s.id, () {
        final a = SiteAuth(site: s, secrets: secrets, httpClient: _http);
        a.addListener(() {
          _api.remove(s.id);
          notifyListeners();
        });
        return a;
      });

  SiteApi apiFor(SiteEntry s) => _api.putIfAbsent(s.id, () {
        final client = CachingClient(
          store: storeFor(s),
          namespace: s.id,
          auth: authFor(s),
          inner: _http,
          maxBytes: offlineLimitMb * 1024 * 1024,
          extraHeaders: {if (s.siteaccess != null) 'X-Siteaccess': s.siteaccess!},
        );
        return SiteApi(site: s, client: client, imageAliases: '${config.thumbnailAlias},${config.imageAlias}');
      });

  SiteApi get api => apiFor(_current!);
  SiteAuth get auth => authFor(_current!);
  EditorOps get editor {
    final c = caps;
    return EditorOps(
      api,
      rest: c.editorial == null ? null : EditorialRest(api, uploadClient: _http),
      draftEditing: c.editorial?.draftEditing ?? false,
      signedUploads: c.signedUploads,
    );
  }
  AdminOps get admin => AdminOps(api);
  Capabilities get caps => _current == null ? const Capabilities() : (_caps[_current!.id] ?? const Capabilities());
  bool get signedIn => _current != null && auth.session.signedIn;

  List<AppMode> get availableModes => [
        if (config.readerMode) AppMode.reader,
        if (config.editorMode && caps.canEdit) AppMode.editor,
        if (config.adminMode && caps.canAdmin) AppMode.admin,
      ];

  void setMode(AppMode m) {
    if (!availableModes.contains(m)) return;
    mode = m;
    if (_current != null) local.setString('mode.${_current!.id}', m.name);
    notifyListeners();
  }

  Future<void> selectSite(String id) async {
    final s = sites.where((x) => x.id == id).firstOrNull;
    if (s == null) return;
    _current = s;
    await local.setCurrentSite(id);
    await authFor(s).load();
    final m = local.getString('mode.$id');
    mode = AppMode.values.firstWhere((x) => x.name == m, orElse: () => AppMode.reader);
    notifyListeners();
    await refreshCapabilities();
  }

  /// Checks a URL and returns a site entry for it (spec 7: adding a site), or throws [ApiError].
  Future<SiteEntry> probeSite(String input) async {
    var url = input.trim();
    if (!url.contains('://')) url = 'https://$url';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) throw ApiError(ApiErrorKind.badInput, message: 'url');
    if (uri.scheme != 'https') throw ApiError(ApiErrorKind.badInput, message: 'https');
    final base = '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}${uri.path.replaceAll(RegExp(r'/+$'), '')}';
    http.Response r;
    try {
      r = await _http.get(Uri.parse('$base/api/content/v1/version')).timeout(const Duration(seconds: 15));
    } catch (e) {
      throw ApiError(ApiErrorKind.network, message: '$e');
    }
    if (r.statusCode == 404) throw ApiError(ApiErrorKind.disabled, status: 404);
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ApiError(ApiErrorKind.notFound, message: 'not-exponential');
    }
    if (j['api'] == null) throw ApiError(ApiErrorKind.notFound, message: 'not-exponential');
    var name = uri.host;
    try {
      final rr = await _http.get(Uri.parse('$base/api/content/v1/resolve?urlAlias=/&path=/'));
      if (rr.statusCode == 200) {
        name = (jsonDecode(utf8.decode(rr.bodyBytes)) as Map)['name'] as String? ?? name;
      }
    } catch (_) {}
    final id = uri.host.replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    return SiteEntry(id: id, name: name, baseUrl: base);
  }

  Future<void> addSite(SiteEntry s, {bool select = true}) async {
    sites.removeWhere((x) => x.id == s.id);
    sites.add(s);
    await local.setUserSites(sites.where((x) => !x.fromConfig).map((x) => x.toJson()).toList());
    if (select) await selectSite(s.id);
    notifyListeners();
  }

  Future<void> removeSite(String id) async {
    final s = sites.where((x) => x.id == id).firstOrNull;
    if (s == null || s.fromConfig) return;
    await authFor(s).signOut();
    await storeFor(s).clear();
    sites.remove(s);
    _api.remove(id);
    await local.setUserSites(sites.where((x) => !x.fromConfig).map((x) => x.toJson()).toList());
    if (_current?.id == id) {
      _current = sites.firstOrNull;
      if (_current != null) await selectSite(_current!.id);
    }
    notifyListeners();
  }

  /// Spec 15: operations, session and the modes the user has.
  Future<void> refreshCapabilities() async {
    final s = _current;
    if (s == null) return;
    final api = apiFor(s);
    Set<String> ops = const {};
    SessionInfo? info;
    try {
      ops = await SiteApi.guard(api.operationIds);
    } catch (_) {}
    try {
      final i = await SiteApi.guard(() => EditorOps(api).session());
      info = i;
      final a = authFor(s);
      if (!i.anonymous && a.session.userId != i.userId) {
        await a.save(a.session
          ..userId = i.userId
          ..login = i.login
          ..userName = i.name);
      }
    } catch (_) {}
    final signedIn = authFor(s).session.signedIn && !(info?.anonymous ?? true);
    var canEdit = signedIn;
    var canAdmin = false;
    if (signedIn) {
      if (ops.contains('access.check')) {
        try {
          final a = await api.accessCheck(
              ['content/create', 'content/edit', 'setup/managecache', 'setup/system_info', 'user/read']);
          canEdit = a['content/create'] != 'no' || a['content/edit'] != 'no';
          canAdmin = ['setup/managecache', 'setup/system_info', 'user/read'].any((f) => (a[f] ?? 'no') != 'no');
        } catch (_) {}
      } else {
        canAdmin = ops.any((o) =>
            o.startsWith('health.') || o.startsWith('cache.') || o.startsWith('users.') || o.startsWith('editorial.inbox'));
      }
    }
    EditorialCapabilities? editorial;
    if (signedIn) {
      editorial = await EditorialRest.probe(api);
      if (editorial != null && !editorial.mutationsEnabled) canEdit = false;
    }
    final signedUploads = editorial != null && ops.contains('media.upload.sign');
    _caps[s.id] = Capabilities(
      operations: ops,
      session: info,
      canEdit: canEdit,
      canAdmin: canAdmin,
      loaded: true,
      editorial: editorial,
      signedUploads: signedUploads,
    );
    if (!availableModes.contains(mode)) mode = AppMode.reader;
    notifyListeners();
  }

  Future<void> signIn() async {
    await OAuthSignIn(config, client: _http).signIn(auth);
    _api.remove(_current!.id);
    await refreshCapabilities();
  }

  Future<void> signInWithKey(String key) async {
    await auth.save(Session(siteId: _current!.id, apiKey: key.trim()));
    _api.remove(_current!.id);
    await refreshCapabilities();
  }

  Future<void> signOut() async {
    final s = _current;
    if (s == null) return;
    final principal = authFor(s).principal;
    await authFor(s).signOut();
    // spec 8: the private cache of the user goes with the session
    await storeFor(s).clear(prefix: '${s.id}|$principal|');
    _api.remove(s.id);
    mode = AppMode.reader;
    await refreshCapabilities();
  }

  // ---------------------------------------------------------------- bookmarks, drafts, searches

  List<Bookmark> get bookmarks => _current == null ? const [] : local.bookmarks(_current!.id);

  bool isBookmarked(int contentId) => bookmarks.any((b) => b.contentId == contentId);

  Future<void> toggleBookmark(Item item) async {
    final list = bookmarks.toList();
    final i = list.indexWhere((b) => b.contentId == item.id);
    if (i >= 0) {
      list.removeAt(i);
    } else {
      list.add(Bookmark(
        siteId: _current!.id,
        contentId: item.id,
        locationId: item.locationId,
        name: item.name,
        className: item.className,
        addedAt: DateTime.now(),
        thumbnail: item.firstImage?.urlFor(config.thumbnailAlias),
      ));
    }
    await local.setBookmarks(_current!.id, list);
    notifyListeners();
  }

  List<DraftRef> get drafts => _current == null ? const [] : local.drafts(_current!.id);

  Future<void> saveDraftRef(DraftRef d) async {
    final list = drafts.where((x) => x.key != d.key).toList()..add(d);
    await local.setDrafts(_current!.id, list);
    notifyListeners();
  }

  Future<void> removeDraftRef(String key) async {
    await local.setDrafts(_current!.id, drafts.where((x) => x.key != key).toList());
    notifyListeners();
  }

  List<String> get recentSearches => _current == null ? const [] : local.recentSearches(_current!.id);

  Future<void> addRecentSearch(String q) async {
    final list = [q, ...recentSearches.where((x) => x != q)];
    await local.setRecentSearches(_current!.id, list);
  }

  Future<void> clearRecentSearches() async {
    await local.setRecentSearches(_current!.id, const []);
    notifyListeners();
  }

  // ---------------------------------------------------------------- offline (spec 8)

  List<String> get pinned => _current == null ? const [] : local.pinned(_current!.id);

  bool isPinned(int contentId) => pinned.contains('$contentId');

  /// Pins the answers of a content item (and refetches them now so they are stored).
  Future<void> setPinned(Item item, bool on) async {
    final s = _current!;
    final api = apiFor(s);
    final list = pinned.toList()..remove('${item.id}');
    if (on) list.add('${item.id}');
    await local.setPinned(s.id, list);
    final store = storeFor(s);
    final keys = await store.keys(prefix: '${s.id}|');
    for (final k in keys) {
      if (k.endsWith('/content/${item.id}') ||
          k.contains('/content/${item.id}?') ||
          (item.locationId != null && (k.contains('/locations/${item.locationId}?') || k.endsWith('/locations/${item.locationId}')))) {
        await store.setPinned(k, on);
      }
    }
    if (on) {
      try {
        await api.content(item.id);
        final keys2 = await store.keys(prefix: '${s.id}|');
        for (final k in keys2.where((k) => k.contains('/content/${item.id}'))) {
          await store.setPinned(k, true);
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<int> offlineBytes() async => _current == null ? 0 : storeFor(_current!).totalBytes();

  Future<void> clearOffline() async {
    if (_current == null) return;
    await storeFor(_current!).clear(keepPinned: false);
    await local.setPinned(_current!.id, const []);
    notifyListeners();
  }

  // ---------------------------------------------------------------- settings

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    await local.setString('settings.theme', m.name);
    notifyListeners();
  }

  Future<void> setHighContrast(bool v) async {
    highContrast = v;
    await local.setBool('settings.highContrast', v);
    notifyListeners();
  }

  Future<void> setLocale(Locale? l) async {
    locale = l;
    await local.setString('settings.locale', l?.languageCode ?? '');
    notifyListeners();
  }

  Future<void> setTextScale(double v) async {
    textScale = v;
    await local.setDouble('settings.textScale', v);
    notifyListeners();
  }

  Future<void> setOfflineLimit(int mb) async {
    offlineLimitMb = mb;
    await local.setInt('settings.offlineLimitMb', mb);
    _api.clear();
    notifyListeners();
  }

  Future<void> setDataSaver(bool v) async {
    dataSaver = v;
    await local.setBool('settings.dataSaver', v);
    notifyListeners();
  }
}

/// Makes [AppState] reachable from every widget.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// The state when there is one above [context] (widgets shown outside the app, as in widget tests).
  static AppState? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()?.notifier;
}
