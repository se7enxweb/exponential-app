// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../config/app_config.dart';
import '../http/caching_client.dart';

/// The credentials of one site (spec 5.3 `Session`).
class Session {
  Session({
    required this.siteId,
    this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.apiKey,
    this.userId,
    this.login,
    this.userName,
  });

  final String siteId;
  String? accessToken;
  String? refreshToken;
  DateTime? expiresAt;

  /// A personal API key (`expk_...`), the advanced alternative to OAuth.
  String? apiKey;
  int? userId;
  String? login;
  String? userName;

  bool get signedIn => accessToken != null || apiKey != null;

  Map<String, dynamic> toJson() => {
        'siteId': siteId,
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAt': expiresAt?.toIso8601String(),
        'apiKey': apiKey,
        'userId': userId,
        'login': login,
        'userName': userName,
      };

  factory Session.fromJson(Map<String, dynamic> j) => Session(
        siteId: j['siteId'] as String,
        accessToken: j['accessToken'] as String?,
        refreshToken: j['refreshToken'] as String?,
        expiresAt: DateTime.tryParse(j['expiresAt'] as String? ?? ''),
        apiKey: j['apiKey'] as String?,
        userId: j['userId'] as int?,
        login: j['login'] as String?,
        userName: j['userName'] as String?,
      );
}

/// Secret storage: the platform secure store on devices; memory only on the web (spec 6: never localStorage).
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  factory SecretStore.platform() => kIsWeb ? MemorySecretStore() : _SecureSecretStore();
}

class MemorySecretStore implements SecretStore {
  final Map<String, String> _m = {};
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
  @override
  Future<void> delete(String key) async => _m.remove(key);
}

class _SecureSecretStore implements SecretStore {
  final _s = const FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

/// Holds the session of one site, adds its header to requests and refreshes OAuth tokens (spec 6, steps 4-5).
class SiteAuth extends ChangeNotifier implements AuthHeaderSource {
  SiteAuth({required this.site, required this.secrets, http.Client? httpClient})
      : _http = httpClient ?? http.Client(),
        session = Session(siteId: site.id);

  final SiteEntry site;
  final SecretStore secrets;
  final http.Client _http;
  Session session;
  Future<bool>? _refreshing;

  String get _key => 'session.${site.id}';

  Future<void> load() async {
    final raw = await secrets.read(_key);
    if (raw != null) {
      try {
        session = Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        session = Session(siteId: site.id);
      }
    }
    notifyListeners();
  }

  Future<void> save(Session s) async {
    session = s;
    await secrets.write(_key, jsonEncode(s.toJson()));
    notifyListeners();
  }

  Future<void> signOut() async {
    session = Session(siteId: site.id);
    await secrets.delete(_key);
    notifyListeners();
  }

  @override
  String get principal => session.userId?.toString() ?? (session.signedIn ? 'user' : 'anonymous');

  @override
  Future<String?> authorization() async {
    if (session.apiKey != null) return 'Bearer ${session.apiKey}';
    if (session.accessToken == null) return null;
    final exp = session.expiresAt;
    if (exp != null && DateTime.now().isAfter(exp.subtract(const Duration(seconds: 60)))) {
      await refresh();
    }
    return session.accessToken == null ? null : 'Bearer ${session.accessToken}';
  }

  @override
  Future<bool> refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    final rt = session.refreshToken;
    if (rt == null) {
      if (session.accessToken != null) await signOut();
      return false;
    }
    try {
      final r = await _http.post(site.token, body: {
        'grant_type': 'refresh_token',
        'refresh_token': rt,
        'client_id': site.clientId,
      });
      if (r.statusCode != 200) {
        await signOut();
        return false;
      }
      await save(applyTokenAnswer(session, jsonDecode(r.body) as Map<String, dynamic>));
      return true;
    } catch (_) {
      // offline: keep the session, the request fails and is retried later
      return false;
    }
  }

  /// Applies the token endpoint's JSON answer to a session.
  static Session applyTokenAnswer(Session s, Map<String, dynamic> j) {
    final expiresIn = j['expires_in'];
    return Session(
      siteId: s.siteId,
      accessToken: j['access_token'] as String?,
      refreshToken: (j['refresh_token'] as String?) ?? s.refreshToken,
      expiresAt: expiresIn is num ? DateTime.now().add(Duration(seconds: expiresIn.toInt())) : null,
      userId: s.userId,
      login: s.login,
      userName: s.userName,
    );
  }
}
