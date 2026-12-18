// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

import '../../config/app_config.dart';
import '../api/errors.dart';
import 'pkce.dart';
import 'session.dart';

/// The fixed loopback port desktop builds listen on (spec G2: the kernel matches one exact redirect URI).
const desktopLoopbackPort = 47913;

/// The redirect URI of this platform (spec section 6).
String redirectUriFor(AppConfig config) {
  if (kIsWeb) return Uri.base.resolve('auth.html').toString();
  switch (defaultTargetPlatform) {
    case TargetPlatform.windows:
    case TargetPlatform.linux:
      return 'http://127.0.0.1:$desktopLoopbackPort/oauth/callback';
    default:
      return '${config.urlScheme}:/oauth/callback';
  }
}

String _callbackScheme(AppConfig config) {
  if (kIsWeb) return Uri.base.scheme;
  switch (defaultTargetPlatform) {
    case TargetPlatform.windows:
    case TargetPlatform.linux:
      return 'http://127.0.0.1:$desktopLoopbackPort';
    default:
      return config.urlScheme;
  }
}

/// Builds the authorize URL (exposed for tests).
Uri authorizeUrl(SiteEntry site, String redirectUri, Pkce pkce) => site.authorize.replace(queryParameters: {
      'response_type': 'code',
      'client_id': site.clientId,
      'redirect_uri': redirectUri,
      'state': pkce.state,
      'code_challenge': pkce.challenge,
      'code_challenge_method': 'S256',
      // an explicit empty scope: the site's consent form posts scope back, and a kernel that keys the consent by it
      // (6.0.15 before the fix) refuses an Authorize whose request named no scope
      'scope': '',
    });

/// The authorization code flow with PKCE in the system browser.
class OAuthSignIn {
  OAuthSignIn(this.config, {http.Client? client}) : _http = client ?? http.Client();

  final AppConfig config;
  final http.Client _http;

  Future<Session> signIn(SiteAuth auth) async {
    final site = auth.site;
    final pkce = Pkce.generate();
    final redirect = redirectUriFor(config);
    final result = await FlutterWebAuth2.authenticate(
      url: authorizeUrl(site, redirect, pkce).toString(),
      callbackUrlScheme: _callbackScheme(config),
    );
    final back = Uri.parse(result);
    final error = back.queryParameters['error'];
    if (error != null) {
      throw ApiError(ApiErrorKind.forbidden, message: back.queryParameters['error_description'] ?? error, code: error);
    }
    if (back.queryParameters['state'] != pkce.state) {
      throw ApiError(ApiErrorKind.forbidden, message: 'The sign-in answer did not match the request (state).');
    }
    final code = back.queryParameters['code'];
    if (code == null) throw ApiError(ApiErrorKind.unknown, message: 'No authorization code.');
    final r = await _http.post(site.token, body: {
      'grant_type': 'authorization_code',
      'client_id': site.clientId,
      'code': code,
      'redirect_uri': redirect,
      'code_verifier': pkce.verifier,
    });
    if (r.statusCode != 200) {
      String? err;
      try {
        err = (jsonDecode(r.body) as Map<String, dynamic>)['error'] as String?;
      } catch (_) {}
      throw ApiError(ApiError.kindFor(r.statusCode, err), status: r.statusCode, code: err, message: err);
    }
    final s = SiteAuth.applyTokenAnswer(Session(siteId: site.id), jsonDecode(r.body) as Map<String, dynamic>);
    await auth.save(s);
    return s;
  }
}
