// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';
import 'dart:typed_data';

import 'package:exponential_app/config/app_config.dart';
import 'package:exponential_app/core/api/editorial_rest.dart';
import 'package:exponential_app/core/api/errors.dart';
import 'package:exponential_app/core/api/operations.dart';
import 'package:exponential_app/core/api/site_api.dart';
import 'package:exponential_app/core/http/caching_client.dart';
import 'package:exponential_app/core/storage/cache_store_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _site = SiteEntry(id: 't', name: 'T', baseUrl: 'https://site.example');
const _json = {'content-type': 'application/json'};

/// A kernel mock: [newKernel] answers the editorial and media operations of 6.0.15, an old one answers 404 there.
class KernelMock {
  KernelMock({required this.newKernel, this.currentVersion = 3, this.graphqlDraftEditing = true});
  final bool newKernel;

  /// graphql.ini DraftEditing: off, the schema has no updateDraft and discardDraft (the kernel's default).
  final bool graphqlDraftEditing;
  final int currentVersion;
  final List<String> calls = [];
  final List<String> graphqlOps = [];

  http.Client get client => MockClient((r) async {
        final p = r.url.path.replaceFirst('/api/content/v1', '');
        calls.add('${r.method} $p');
        if (p == '/api/graphql') {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          final q = body['query'] as String;
          final op = RegExp(r'(query|mutation) (\w+)').firstMatch(q)!.group(2)!;
          graphqlOps.add(op);
          if (!graphqlDraftEditing && (op == 'DiscardDraft' || op == 'UpdateDraft')) {
            final field = op == 'DiscardDraft' ? 'discardDraft' : 'updateDraft';
            return http.Response(
                jsonEncode({
                  'errors': [
                    {'message': 'Cannot query field "$field" on type "Mutation".', 'extensions': {'code': 'VALIDATION'}}
                  ]
                }),
                200,
                headers: _json);
          }
          final data = switch (op) {
            'CreateContent' => {'createContent': {'status': 'DRAFT', 'contentId': 7, 'nodeId': 70, 'version': 1}},
            'UpdateDraft' => {'updateDraft': {'status': 'DRAFT', 'contentId': 5, 'nodeId': 50, 'version': 4}},
            'UpdateContent' => {'updateContent': {'status': 'DRAFT', 'contentId': 5, 'nodeId': 50, 'version': 4}},
            'DiscardDraft' => {'discardDraft': {'status': 'DELETED', 'contentId': 5, 'version': 4}},
            'PublishDraft' => {'publishDraft': {'status': 'PUBLISHED', 'contentId': 5, 'nodeId': 50, 'version': 4}},
            'ContentVersion' => {'content': {'id': 5, 'currentVersion': currentVersion}},
            _ => <String, dynamic>{},
          };
          return http.Response(jsonEncode({'data': data}), 200, headers: _json);
        }
        if (!newKernel && (p.startsWith('/editorial') || p.startsWith('/media'))) {
          return http.Response('{"error_message":"Not Found"}', 404, headers: _json);
        }
        if (p == '/editorial/capabilities') {
          return http.Response(
              jsonEncode({'mutationsEnabled': true, 'draftEditing': true, 'editLocks': false, 'maxUploadSize': 33554432, 'languages': ['eng-GB']}),
              200, headers: _json);
        }
        if (p == '/editorial/content') {
          return http.Response(jsonEncode({'status': 'DRAFT', 'contentId': 9, 'nodeId': 90, 'version': 1}), 200, headers: _json);
        }
        if (p == '/editorial/objects/5/drafts') return http.Response('{"objectId":5,"version":4,"status":"draft"}', 200, headers: _json);
        if (p.endsWith('/publish')) {
          final m = RegExp(r'/editorial/objects/(\d+)/versions/(\d+)/publish').firstMatch(p)!;
          return http.Response(jsonEncode({'objectId': int.parse(m[1]!), 'version': int.parse(m[2]!), 'status': 'published', 'deferred': false}),
              200, headers: _json);
        }
        if (p.endsWith('/discard')) return http.Response('{"objectId":5,"version":4,"status":"discarded"}', 200, headers: _json);
        if (p == '/editorial/my-drafts') {
          return http.Response(jsonEncode({'items': [{'objectId': 5, 'version': 4, 'name': 'A', 'classIdentifier': 'article', 'language': 'eng-GB'}], 'total': 1, 'offset': 0, 'limit': 50}),
              200, headers: _json);
        }
        if (p.endsWith('/preview-token')) return http.Response('{"token":"exp1.a.b"}', 200, headers: _json);
        if (p == '/media/uploads' && r.method == 'POST') {
          return http.Response(jsonEncode({'upload': {'uploadId': 'u1', 'state': 'signed'}, 'url': 'https://site.example/api/content/v1/media/uploads/u1/file?expires=1&signature=s', 'method': 'PUT', 'headers': {'Content-Type': 'image/png'}, 'maxBytes': 100}),
              200, headers: _json);
        }
        if (p == '/media/uploads/u1/file' && r.method == 'PUT') return http.Response('{"uploadId":"u1","state":"received"}', 200, headers: _json);
        if (p == '/media/uploads/u1/commit') return http.Response('{"uploadId":"u1","state":"committed"}', 200, headers: _json);
        return http.Response('{}', 404, headers: _json);
      });
}

Future<EditorOps> _ops(KernelMock k) async {
  final client = k.client;
  final api = SiteApi(site: _site, client: CachingClient(store: MemoryCacheStore(), namespace: 't', inner: client));
  final caps = await EditorialRest.probe(api);
  return EditorOps(api,
      rest: caps == null ? null : EditorialRest(api, uploadClient: client),
      draftEditing: caps?.draftEditing ?? false,
      signedUploads: caps != null);
}

void main() {
  group('new kernel (editorial operations of 6.0.15)', () {
    test('capabilities are read', () async {
      final k = KernelMock(newKernel: true);
      final ops = await _ops(k);
      expect(ops.usesRest, isTrue);
      expect(ops.draftEditing, isTrue);
    });

    test('create goes to editorialContentCreate, publish to editorialDraftsPublish', () async {
      final k = KernelMock(newKernel: true);
      final ops = await _ops(k);
      final r = await ops.create(parentId: 2, classIdentifier: 'article', fields: [FieldInput('title', value: 'Hello')], remoteId: 'app-1');
      expect(r.contentId, 9);
      expect(r.version, 1);
      final p = await ops.publish(9, 1);
      expect(p.status, 'PUBLISHED');
      expect(k.calls, containsAll(['POST /editorial/content', 'POST /editorial/objects/9/versions/1/publish']));
      expect(k.graphqlOps, isNot(contains('CreateContent')));
    });

    test('a file goes by signed upload into the new draft', () async {
      final k = KernelMock(newKernel: true);
      final ops = await _ops(k);
      await ops.create(
        parentId: 2,
        classIdentifier: 'image',
        fields: [FieldInput('name', value: 'Dot'), FieldInput('image', value: 'An orange dot', bytes: Uint8List(8), filename: 'dot.png', mimeType: 'image/png')],
        remoteId: 'app-2',
      );
      expect(k.calls, containsAllInOrder(['POST /editorial/content', 'POST /media/uploads', 'PUT /media/uploads/u1/file', 'POST /media/uploads/u1/commit']));
    });

    test('an update makes an editorial draft and writes its fields', () async {
      final k = KernelMock(newKernel: true);
      final ops = await _ops(k);
      final r = await ops.update(5, [FieldInput('title', value: 'New')], language: 'eng-GB');
      expect(r.version, 4);
      expect(k.calls, contains('POST /editorial/objects/5/drafts'));
      expect(k.graphqlOps, contains('UpdateDraft'));
    });

    test('publish with an older expected version is a conflict', () async {
      final k = KernelMock(newKernel: true, currentVersion: 3);
      final ops = await _ops(k);
      expect(() => ops.publish(5, 4, expectedVersion: 2), throwsA(isA<ApiError>().having((e) => e.kind, 'kind', ApiErrorKind.conflict)));
      final ok = await ops.publish(5, 4, expectedVersion: 3);
      expect(ok.status, 'PUBLISHED');
    });

    test('my drafts, preview token, discard and locations use the editorial operations', () async {
      final k = KernelMock(newKernel: true);
      final ops = await _ops(k);
      expect((await ops.myDrafts()).single['objectId'], 5);
      expect(await ops.previewToken(5, version: 4), 'exp1.a.b');
      await ops.discard(5, 4);
      expect(k.calls, containsAll(['GET /editorial/my-drafts', 'POST /editorial/objects/5/versions/4/preview-token', 'POST /editorial/objects/5/versions/4/discard']));
    });
  });

  group('old kernel (no editorial operations)', () {
    test('everything falls back to GraphQL', () async {
      final k = KernelMock(newKernel: false);
      final ops = await _ops(k);
      expect(ops.usesRest, isFalse);
      final r = await ops.create(parentId: 2, classIdentifier: 'article', fields: [FieldInput('title', value: 'Hello')], remoteId: 'app-3');
      expect(r.contentId, 7);
      await ops.publish(5, 4, expectedVersion: 3);
      expect(k.graphqlOps, containsAll(['CreateContent', 'PublishDraft']));
      expect(k.calls.where((c) => c.startsWith('POST /editorial')), isEmpty);
      expect(await ops.myDrafts(), isEmpty);
    });
  });

  group('discard on every path', () {
    test('new kernel: the editorial operation', () async {
      final k = KernelMock(newKernel: true);
      final ops = await _ops(k);
      await ops.discard(5, 4);
      expect(k.calls, contains('POST /editorial/objects/5/versions/4/discard'));
      expect(k.graphqlOps, isNot(contains('DiscardDraft')));
    });

    test('old kernel with DraftEditing: GraphQL discardDraft', () async {
      final k = KernelMock(newKernel: false);
      final ops = await _ops(k);
      final r = await ops.discard(5, 4);
      expect(r.status, 'DELETED');
      expect(k.graphqlOps, contains('DiscardDraft'));
    });

    test('old kernel without DraftEditing: a missing mutation is "disabled", not bad input', () async {
      final k = KernelMock(newKernel: false, graphqlDraftEditing: false);
      final ops = await _ops(k);
      await expectLater(ops.discard(5, 4), throwsA(isA<ApiError>().having((e) => e.kind, 'kind', ApiErrorKind.disabled)));
    });
  });
}
