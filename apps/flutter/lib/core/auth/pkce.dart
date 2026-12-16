// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

const _unreserved = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

/// RFC 7636 PKCE values (spec section 6).
class Pkce {
  Pkce._(this.verifier, this.challenge, this.state);

  final String verifier;
  final String challenge;
  final String state;

  factory Pkce.generate({Random? random, int length = 64}) {
    final rnd = random ?? Random.secure();
    final verifier = List.generate(length, (_) => _unreserved[rnd.nextInt(_unreserved.length)]).join();
    final stateBytes = List<int>.generate(32, (_) => rnd.nextInt(256));
    return Pkce._(verifier, challengeFor(verifier), base64UrlNoPad(stateBytes));
  }

  /// BASE64URL(SHA256(verifier)) without padding.
  static String challengeFor(String verifier) => base64UrlNoPad(sha256.convert(ascii.encode(verifier)).bytes);

  static String base64UrlNoPad(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

  static bool isValidVerifier(String v) =>
      v.length >= 43 && v.length <= 128 && v.split('').every(_unreserved.contains);
}
