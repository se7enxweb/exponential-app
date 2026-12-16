// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:io';

import 'package:exponential_app/core/api/operations.dart';
import 'package:flutter_test/flutter_test.dart';

String _norm(String s) => s.replaceAll(RegExp(r'#[^\n]*'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

void main() {
  // The documents the app sends are those of contract/graphql/ that every platform shares (spec 5.2).
  final shared = ['session', 'content', 'locations', 'media']
      .map((n) => _norm(File('../../contract/graphql/$n.graphql').readAsStringSync()))
      .join(' ');

  for (final e in {
    'session': Gql.session,
    'contentVersion': Gql.contentVersion,
    'createContent': Gql.createContent,
    'updateContent': Gql.updateContent,
    'updateDraft': Gql.updateDraft,
    'translateContent': Gql.translateContent,
    'publishDraft': Gql.publishDraft,
    'discardDraft': Gql.discardDraft,
    'createPreviewToken': Gql.createPreviewToken,
    'addLocation': Gql.addLocation,
    'moveContent': Gql.moveContent,
    'hideContent': Gql.hideContent,
    'revealContent': Gql.revealContent,
    'deleteLocation': Gql.deleteLocation,
    'uploadImage': Gql.uploadImage,
  }.entries) {
    test('${e.key} is in contract/graphql', () => expect(shared, contains(_norm(e.value))));
  }
}
