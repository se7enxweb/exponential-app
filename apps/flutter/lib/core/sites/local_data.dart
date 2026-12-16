// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Spec 5.3 `Bookmark`.
class Bookmark {
  Bookmark({
    required this.siteId,
    required this.contentId,
    required this.locationId,
    required this.name,
    required this.className,
    required this.addedAt,
    this.thumbnail,
  });

  final String siteId;
  final int contentId;
  final int? locationId;
  final String name;
  final String className;
  final DateTime addedAt;
  final String? thumbnail;

  Map<String, dynamic> toJson() => {
        'siteId': siteId,
        'contentId': contentId,
        'locationId': locationId,
        'name': name,
        'className': className,
        'addedAt': addedAt.toIso8601String(),
        'thumbnail': thumbnail,
      };

  factory Bookmark.fromJson(Map<String, dynamic> j) => Bookmark(
        siteId: j['siteId'] as String,
        contentId: j['contentId'] as int,
        locationId: j['locationId'] as int?,
        name: j['name'] as String? ?? '',
        className: j['className'] as String? ?? '',
        addedAt: DateTime.tryParse(j['addedAt'] as String? ?? '') ?? DateTime.now(),
        thumbnail: j['thumbnail'] as String?,
      );
}

/// Spec 5.3 `DraftRef`, plus the autosaved form (spec E3: never lose typing).
class DraftRef {
  DraftRef({
    required this.key,
    required this.siteId,
    required this.classIdentifier,
    required this.name,
    required this.modified,
    this.contentId,
    this.version,
    this.parentId,
    this.language,
    this.values = const {},
    this.pendingSave = false,
  });

  /// `<contentId>:<version>` for server drafts, `new:<uuid>` for content not yet created.
  final String key;
  final String siteId;
  final String classIdentifier;
  final String name;
  final DateTime modified;
  final int? contentId;
  final int? version;
  final int? parentId;
  final String? language;
  final Map<String, String?> values;

  /// Saved while offline; sent when the connection is back (spec 8).
  final bool pendingSave;

  bool get localOnly => contentId == null;

  DraftRef copyWith({
    String? name,
    DateTime? modified,
    int? contentId,
    int? version,
    Map<String, String?>? values,
    bool? pendingSave,
  }) =>
      DraftRef(
        key: key,
        siteId: siteId,
        classIdentifier: classIdentifier,
        name: name ?? this.name,
        modified: modified ?? this.modified,
        contentId: contentId ?? this.contentId,
        version: version ?? this.version,
        parentId: parentId,
        language: language,
        values: values ?? this.values,
        pendingSave: pendingSave ?? this.pendingSave,
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'siteId': siteId,
        'classIdentifier': classIdentifier,
        'name': name,
        'modified': modified.toIso8601String(),
        'contentId': contentId,
        'version': version,
        'parentId': parentId,
        'language': language,
        'values': values,
        'pendingSave': pendingSave,
      };

  factory DraftRef.fromJson(Map<String, dynamic> j) => DraftRef(
        key: j['key'] as String,
        siteId: j['siteId'] as String,
        classIdentifier: j['classIdentifier'] as String? ?? '',
        name: j['name'] as String? ?? '',
        modified: DateTime.tryParse(j['modified'] as String? ?? '') ?? DateTime.now(),
        contentId: j['contentId'] as int?,
        version: j['version'] as int?,
        parentId: j['parentId'] as int?,
        language: j['language'] as String?,
        values: ((j['values'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', v as String?)),
        pendingSave: j['pendingSave'] as bool? ?? false,
      );
}

/// Non-secret local data in shared preferences: sites added by the user, bookmarks, drafts, recent searches,
/// settings. Secrets live in [SecretStore].
class LocalData {
  LocalData(this._prefs);
  final SharedPreferences _prefs;

  static Future<LocalData> open() async => LocalData(await SharedPreferences.getInstance());

  List<Map<String, dynamic>> _list(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _setList(String key, List<Map<String, dynamic>> v) => _prefs.setString(key, jsonEncode(v));

  List<Map<String, dynamic>> get userSites => _list('sites.user');
  Future<void> setUserSites(List<Map<String, dynamic>> v) => _setList('sites.user', v);

  String? get currentSite => _prefs.getString('sites.current');
  Future<void> setCurrentSite(String id) => _prefs.setString('sites.current', id);

  List<Bookmark> bookmarks(String siteId) =>
      _list('bookmarks.$siteId').map(Bookmark.fromJson).toList()..sort((a, b) => b.addedAt.compareTo(a.addedAt));
  Future<void> setBookmarks(String siteId, List<Bookmark> v) =>
      _setList('bookmarks.$siteId', v.map((b) => b.toJson()).toList());

  List<DraftRef> drafts(String siteId) =>
      _list('drafts.$siteId').map(DraftRef.fromJson).toList()..sort((a, b) => b.modified.compareTo(a.modified));
  Future<void> setDrafts(String siteId, List<DraftRef> v) =>
      _setList('drafts.$siteId', v.map((d) => d.toJson()).toList());

  List<String> recentSearches(String siteId) => _prefs.getStringList('search.recent.$siteId') ?? const [];
  Future<void> setRecentSearches(String siteId, List<String> v) =>
      _prefs.setStringList('search.recent.$siteId', v.take(20).toList());

  List<String> pinned(String siteId) => _prefs.getStringList('offline.pinned.$siteId') ?? const [];
  Future<void> setPinned(String siteId, List<String> v) => _prefs.setStringList('offline.pinned.$siteId', v);

  String? getString(String k) => _prefs.getString(k);
  Future<void> setString(String k, String v) => _prefs.setString(k, v);
  bool? getBool(String k) => _prefs.getBool(k);
  Future<void> setBool(String k, bool v) => _prefs.setBool(k, v);
  double? getDouble(String k) => _prefs.getDouble(k);
  Future<void> setDouble(String k, double v) => _prefs.setDouble(k, v);
  int? getInt(String k) => _prefs.getInt(k);
  Future<void> setInt(String k, int v) => _prefs.setInt(k, v);
  Future<void> remove(String k) => _prefs.remove(k);
}
