// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:math';

import 'package:exponential_app/core/auth/oauth.dart';
import 'package:exponential_app/core/auth/pkce.dart';
import 'package:exponential_app/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('S256 challenge matches the RFC 7636 appendix B vector', () {
    expect(Pkce.challengeFor('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'), 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
  });

  test('generated verifiers are valid and unique', () {
    final a = Pkce.generate(random: Random(1));
    final b = Pkce.generate(random: Random(2));
    expect(Pkce.isValidVerifier(a.verifier), isTrue);
    expect(a.verifier, isNot(b.verifier));
    expect(a.challenge, Pkce.challengeFor(a.verifier));
    expect(a.state.length, greaterThanOrEqualTo(40));
  });

  test('authorize URL carries every PKCE parameter', () {
    const site = SiteEntry(id: 'demo', name: 'Demo', baseUrl: 'https://demo.example.org/');
    final p = Pkce.generate();
    final u = authorizeUrl(site, 'earth.exponential.app:/oauth/callback', p);
    expect(u.path, '/oauth/authorize');
    expect(u.queryParameters['response_type'], 'code');
    expect(u.queryParameters['client_id'], 'exponential-app');
    expect(u.queryParameters['code_challenge_method'], 'S256');
    expect(u.queryParameters['code_challenge'], p.challenge);
    expect(u.queryParameters['state'], p.state);
    expect(site.token.toString(), 'https://demo.example.org/api/auth/v1/oauth/token');
  });
}
