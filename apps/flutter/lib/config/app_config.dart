// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

/// A site the app can talk to (spec section 7).
@immutable
class SiteEntry {
  const SiteEntry({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.siteaccess,
    this.clientId = 'exponential-app',
    this.fromConfig = false,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String? siteaccess;
  final String clientId;
  final bool fromConfig;

  Uri get apiBase => Uri.parse('${_trim(baseUrl)}/api/content/v1');
  Uri get graphql => Uri.parse('${_trim(baseUrl)}/api/graphql');
  Uri get authorize => Uri.parse('${_trim(baseUrl)}/oauth/authorize');
  Uri get token => Uri.parse('${_trim(baseUrl)}/api/auth/v1/oauth/token');
  String get host => Uri.parse(baseUrl).host;

  static String _trim(String s) => s.endsWith('/') ? s.substring(0, s.length - 1) : s;

  factory SiteEntry.fromJson(Map<String, dynamic> j, {bool fromConfig = false}) {
    final oauth = j['oauth'];
    return SiteEntry(
      id: j['id'] as String,
      name: (j['name'] as String?) ?? j['id'] as String,
      baseUrl: j['baseUrl'] as String,
      siteaccess: j['siteaccess'] as String?,
      clientId: oauth is Map && oauth['clientId'] is String ? oauth['clientId'] as String : 'exponential-app',
      fromConfig: fromConfig,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'siteaccess': siteaccess,
        'oauth': {'clientId': clientId},
      };

  @override
  bool operator ==(Object other) => other is SiteEntry && other.id == id && other.baseUrl == baseUrl;

  @override
  int get hashCode => Object.hash(id, baseUrl);
}

/// The white-label configuration (spec section 14). Missing keys take the defaults.
@immutable
class AppConfig {
  const AppConfig({
    this.name = 'Exponential',
    this.shortName = 'Exponential',
    this.bundleId = 'earth.exponential.app',
    this.urlScheme = 'earth.exponential.app',
    this.webOrigin,
    this.supportUrl,
    this.privacyUrl,
    this.sourceUrl = 'https://github.com/se7enxweb/exponential-app',
    this.primary = const Color32(0xFFF15A28),
    this.secondary = const Color32(0xFF1F5FD6),
    this.logo,
    this.logoDark,
    this.fontFamily,
    this.sites = const [],
    this.defaultSite,
    this.allowUserSites = true,
    this.readerMode = true,
    this.editorMode = true,
    this.adminMode = true,
    this.offline = true,
    this.bookmarks = true,
    this.share = true,
    this.requireAltText = true,
    this.defaultMediaParent,
    this.imageAlias = 'large',
    this.thumbnailAlias = 'small',
    this.locales = const ['en', 'de'],
    this.defaultLocale = 'en',
    this.copyrightHolder = 'Exponential Foundation and 7x',
    this.copyrightStartYear = 1998,
    this.forumUrl = 'https://share.exponential.earth',
    this.wikiUrl = 'https://ezpedia.exponential.earth',
    this.issuesUrl = 'https://github.com/se7enxweb/exponential-app/issues',
    this.commercialUrl = 'https://se7enx.com',
    this.websiteUrl = 'https://exponential.earth',
    this.docsUrl = 'https://doc.exponential.earth',
    this.headlessGuideUrl = 'https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md',
    this.oauthGuideUrl = 'https://github.com/se7enxweb/exponential/blob/main/doc/eng-us/headless/oauth-for-apps.md',
    this.flutterWebUrl = 'https://se7enxweb.github.io/exponential-app/',
    this.webAppUrl = 'https://se7enxweb.github.io/exponential-app/web/',
    this.webAppAboutUrl = 'https://se7enxweb.github.io/exponential-app/web/about',
    this.warnings = const [],
  });

  final String copyrightHolder;
  final int copyrightStartYear;
  final String? forumUrl;
  final String? wikiUrl;
  final String? issuesUrl;
  final String? commercialUrl;
  final String? websiteUrl;
  final String? docsUrl;
  final String? headlessGuideUrl;
  final String? oauthGuideUrl;
  final String? flutterWebUrl;
  final String? webAppUrl;
  final String? webAppAboutUrl;

  final String name;
  final String shortName;
  final String bundleId;
  final String urlScheme;
  final String? webOrigin;
  final String? supportUrl;
  final String? privacyUrl;
  final String? sourceUrl;
  final Color32 primary;
  final Color32 secondary;
  final String? logo;
  final String? logoDark;
  final String? fontFamily;
  final List<SiteEntry> sites;
  final String? defaultSite;
  final bool allowUserSites;
  final bool readerMode;
  final bool editorMode;
  final bool adminMode;
  final bool offline;
  final bool bookmarks;
  final bool share;
  final bool requireAltText;
  final int? defaultMediaParent;
  final String imageAlias;
  final String thumbnailAlias;
  final List<String> locales;
  final String defaultLocale;

  /// Unknown keys and values that were replaced by defaults.
  final List<String> warnings;

  static const _known = {'\$schema', 'app', 'brand', 'sites', 'modes', 'features', 'media', 'locales', 'defaultLocale', 'apple', 'support', 'windows'};

  factory AppConfig.fromJson(Map<String, dynamic> j) {
    final warnings = <String>[];
    for (final k in j.keys) {
      if (!_known.contains(k)) warnings.add('Unknown key "$k" ignored.');
    }
    Map<String, dynamic> obj(String k) => j[k] is Map ? (j[k] as Map).cast<String, dynamic>() : const {};
    final app = obj('app');
    final brand = obj('brand');
    final sites = obj('sites');
    final modes = obj('modes');
    final features = obj('features');
    final media = obj('media');
    final support = obj('support');
    String? link(String k, String? fallback) => support.containsKey(k) ? support[k] as String? : fallback;

    Color32 color(String key, Color32 fallback) {
      final v = brand[key];
      if (v == null) return fallback;
      final c = Color32.tryParse(v.toString());
      if (c == null) {
        warnings.add('brand.$key "$v" is not a #RRGGBB color; the default is used.');
        return fallback;
      }
      return c;
    }

    final list = <SiteEntry>[];
    if (sites['list'] is List) {
      for (final s in sites['list'] as List) {
        if (s is Map && s['id'] is String && s['baseUrl'] is String) {
          final base = s['baseUrl'] as String;
          if (!base.startsWith('https://') && !(kDebugMode && base.startsWith('http://'))) {
            warnings.add('Site "${s['id']}" is not https and was left out.');
            continue;
          }
          list.add(SiteEntry.fromJson(s.cast<String, dynamic>(), fromConfig: true));
        }
      }
    }
    const d = AppConfig();
    return AppConfig(
      name: (app['name'] as String?) ?? d.name,
      shortName: (app['shortName'] as String?) ?? (app['name'] as String?) ?? d.shortName,
      bundleId: (app['bundleId'] as String?) ?? d.bundleId,
      urlScheme: (app['urlScheme'] as String?) ?? d.urlScheme,
      webOrigin: app['webOrigin'] as String?,
      supportUrl: app['supportUrl'] as String?,
      privacyUrl: app['privacyUrl'] as String?,
      sourceUrl: (app['sourceUrl'] as String?) ?? d.sourceUrl,
      primary: color('primary', d.primary),
      secondary: color('secondary', d.secondary),
      logo: brand['logo'] as String?,
      logoDark: brand['logoDark'] as String?,
      fontFamily: brand['fontFamily'] as String?,
      sites: list,
      defaultSite: sites['default'] as String?,
      allowUserSites: (sites['allowUserSites'] as bool?) ?? true,
      readerMode: (modes['reader'] as bool?) ?? true,
      editorMode: (modes['editor'] as bool?) ?? true,
      adminMode: (modes['admin'] as bool?) ?? true,
      offline: (features['offline'] as bool?) ?? true,
      bookmarks: (features['bookmarks'] as bool?) ?? true,
      share: (features['share'] as bool?) ?? true,
      requireAltText: (features['requireAltText'] as bool?) ?? true,
      defaultMediaParent: media['defaultParentLocationId'] as int?,
      imageAlias: (media['imageAlias'] as String?) ?? d.imageAlias,
      thumbnailAlias: (media['thumbnailAlias'] as String?) ?? d.thumbnailAlias,
      locales: j['locales'] is List ? (j['locales'] as List).whereType<String>().toList() : d.locales,
      defaultLocale: (j['defaultLocale'] as String?) ?? d.defaultLocale,
      copyrightHolder: (app['copyrightHolder'] as String?) ?? d.copyrightHolder,
      copyrightStartYear: (app['copyrightStartYear'] as int?) ?? d.copyrightStartYear,
      forumUrl: link('forumUrl', d.forumUrl),
      wikiUrl: link('wikiUrl', d.wikiUrl),
      issuesUrl: link('issuesUrl', d.issuesUrl),
      commercialUrl: link('commercialUrl', d.commercialUrl),
      websiteUrl: link('websiteUrl', d.websiteUrl),
      docsUrl: link('docsUrl', d.docsUrl),
      headlessGuideUrl: link('headlessGuideUrl', d.headlessGuideUrl),
      oauthGuideUrl: link('oauthGuideUrl', d.oauthGuideUrl),
      flutterWebUrl: link('flutterWebUrl', d.flutterWebUrl),
      webAppUrl: link('webAppUrl', d.webAppUrl),
      webAppAboutUrl: link('webAppAboutUrl', d.webAppAboutUrl),
      warnings: warnings,
    );
  }

  /// Loads the bundled configuration; the web build first tries `/app.config.json` of its origin
  /// so one bundle can be rebranded by replacing a file.
  static Future<AppConfig> load({http.Client? client}) async {
    if (kIsWeb) {
      try {
        final c = client ?? http.Client();
        final r = await c.get(Uri.base.resolve('app.config.json'));
        if (r.statusCode == 200) {
          return AppConfig.fromJson(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
        }
      } catch (_) {
        // fall through to the bundled file
      }
    }
    try {
      final raw = await rootBundle.loadString('assets/config/app.config.json');
      return AppConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppConfig();
    }
  }
}

/// A 32-bit ARGB color value, kept free of Flutter's Color so the config can be tested without a binding.
@immutable
class Color32 {
  const Color32(this.value);
  final int value;

  static Color32? tryParse(String s) {
    final m = RegExp(r'^#([0-9A-Fa-f]{6})$').firstMatch(s.trim());
    if (m == null) return null;
    return Color32(0xFF000000 | int.parse(m.group(1)!, radix: 16));
  }

  @override
  bool operator ==(Object other) => other is Color32 && other.value == value;

  @override
  int get hashCode => value.hashCode;
}
