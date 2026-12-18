// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:typed_data';

import 'editorial_rest.dart';
import 'errors.dart';
import 'models.dart';
import 'site_api.dart';

/// One field value to write (GraphQL `FieldInput`). File fields carry bytes instead of a value.
class FieldInput {
  FieldInput(this.identifier, {this.value, this.format, this.bytes, this.filename, this.mimeType});
  final String identifier;
  final String? value;

  /// `TEXT` or `HTML` for rich text, else null (RAW).
  final String? format;
  final Uint8List? bytes;
  final String? filename;
  final String? mimeType;

  bool get isFile => bytes != null;

  Map<String, dynamic> toJson() => {
        'identifier': identifier,
        if (!isFile || value != null) 'value': value,
        if (format != null) 'format': format,
      };
}

/// The signed-in user and the siteaccess (contract/graphql/session.graphql).
class SessionInfo {
  SessionInfo(this.raw);
  final Map<String, dynamic> raw;
  Map<String, dynamic> get _user => (raw['currentUser'] as Map?)?.cast<String, dynamic>() ?? const {};
  Map<String, dynamic> get _sa => (raw['siteaccess'] as Map?)?.cast<String, dynamic>() ?? const {};
  int? get userId => (_user['id'] as num?)?.toInt();
  String? get login => _user['login'] as String?;
  String? get name => _user['name'] as String?;
  bool get anonymous => _user['anonymous'] as bool? ?? true;
  String? get siteaccess => _sa['name'] as String?;
  List<String> get languages => (_sa['languages'] as List?)?.whereType<String>().toList() ?? const [];
  int? get rootNodeId => (_sa['rootNodeId'] as num?)?.toInt();
  List<({String code, String name})> get translations => (raw['translations'] as List? ?? const [])
      .whereType<Map>()
      .map((m) => (code: '${m['code']}', name: '${m['name'] ?? m['code']}'))
      .toList();
}

const _payload = 'status contentId nodeId version';

/// GraphQL documents of contract/graphql/ (kept identical; test/contract_test.dart compares them).
abstract final class Gql {
  static const session = '''
query Session {
  currentUser { id login name anonymous signedInBy }
  siteaccess { name languages rootNodeId schemaHash }
  translations { code name }
}''';

  static const contentVersion = '''
query ContentVersion(\$id: Int!, \$version: Int, \$language: String) {
  content(id: \$id, version: \$version, language: \$language) {
    id remoteId name classIdentifier currentVersion language languages mainLanguage
    url urlAlias
    mainLocation { id parentId pathString hidden invisible }
    locations { id parentId pathString hidden invisible urlAlias }
    formFields(all: true) { identifier name datatype required value checked }
  }
}''';

  static const createContent = '''
mutation CreateContent(\$parentId: Int!, \$classIdentifier: String!, \$fields: [FieldInput!]!, \$language: String, \$remoteId: String, \$publish: Boolean) {
  createContent(parentId: \$parentId, classIdentifier: \$classIdentifier, fields: \$fields, language: \$language, remoteId: \$remoteId, publish: \$publish) { $_payload }
}''';

  static const updateContent = '''
mutation UpdateContent(\$id: Int!, \$fields: [FieldInput!]!, \$language: String, \$publish: Boolean) {
  updateContent(id: \$id, fields: \$fields, language: \$language, publish: \$publish) { $_payload }
}''';

  static const updateDraft = '''
mutation UpdateDraft(\$id: Int!, \$version: Int!, \$fields: [FieldInput!]!, \$language: String) {
  updateDraft(id: \$id, version: \$version, fields: \$fields, language: \$language) { $_payload }
}''';

  static const translateContent = '''
mutation TranslateContent(\$id: Int!, \$language: String!, \$fields: [FieldInput!], \$publish: Boolean) {
  translateContent(id: \$id, language: \$language, fields: \$fields, publish: \$publish) { $_payload }
}''';

  static const publishDraft = '''
mutation PublishDraft(\$id: Int!, \$version: Int!, \$expectedVersion: Int) {
  publishDraft(id: \$id, version: \$version, expectedVersion: \$expectedVersion) { $_payload }
}''';

  static const discardDraft = '''
mutation DiscardDraft(\$id: Int!, \$version: Int!) {
  discardDraft(id: \$id, version: \$version) { status }
}''';

  static const createPreviewToken = '''
mutation CreatePreviewToken(\$id: Int!, \$version: Int, \$language: String, \$ttl: Int) {
  createPreviewToken(id: \$id, version: \$version, language: \$language, ttl: \$ttl) { token expires contentId version language }
}''';

  static const addLocation =
      r'mutation AddLocation($id: Int!, $parentId: Int!) { addLocation(id: $id, parentId: $parentId) { status nodeId } }';
  static const moveContent =
      r'mutation MoveContent($nodeId: Int!, $newParentId: Int!) { moveContent(nodeId: $nodeId, newParentId: $newParentId) { status nodeId } }';
  static const hideContent = r'mutation HideContent($nodeId: Int!) { hideContent(nodeId: $nodeId) { status } }';
  static const revealContent = r'mutation RevealContent($nodeId: Int!) { revealContent(nodeId: $nodeId) { status } }';
  static const deleteLocation =
      r'mutation DeleteLocation($nodeId: Int!, $trash: Boolean) { deleteContent(nodeId: $nodeId, trash: $trash) { status } }';

  static const uploadImage = '''
mutation UploadImage(\$file: Upload!, \$parentId: Int!, \$name: String, \$alt: String, \$language: String, \$publish: Boolean) {
  uploadImage(file: \$file, parentId: \$parentId, name: \$name, alt: \$alt, language: \$language, publish: \$publish) {
    $_payload
  }
}''';
}

/// Editor operations (spec 5.2, E1-E7).
class EditorOps {
  EditorOps(this.api, {this.rest, this.draftEditing = false, this.signedUploads = false});
  final SiteApi api;

  /// The editorial operations of the site, null when it has none (GraphQL then).
  final EditorialRest? rest;
  final bool draftEditing;
  final bool signedUploads;

  Future<SessionInfo> session() async => SessionInfo(await api.graphql(Gql.session));

  Future<Map<String, dynamic>?> contentVersion(int id, {int? version, String? language}) async {
    final d = await api.graphql(Gql.contentVersion, variables: {'id': id, 'version': version, 'language': language});
    return (d['content'] as Map?)?.cast<String, dynamic>();
  }

  /// The payload of a mutation; an answer without it (a field the site does not know, an empty answer) is an error,
  /// never a silent success.
  MutationResult _result(Map<String, dynamic> d, String field) {
    final m = d[field];
    if (m is! Map) {
      throw ApiError(ApiErrorKind.unknown, message: 'The site answered $field without a result (${d.keys.join(', ')}).');
    }
    return MutationResult.fromJson(m.cast<String, dynamic>());
  }

  /// Sends [fields]; when one carries a file the request is a multipart request (one file per request).
  Future<Map<String, dynamic>> _send(String query, Map<String, dynamic> vars, List<FieldInput> fields) async {
    final file = fields.where((f) => f.isFile).toList();
    final list = fields.map((f) => f.toJson()).toList();
    if (file.isEmpty) return api.graphql(query, variables: {...vars, 'fields': list});
    if (file.length > 1) {
      // The kernel takes several files in one request, but keep requests small and readable: first the
      // text fields with the first file, then one update per further file (as drafts).
      throw UnsupportedError('one file per save');
    }
    final idx = fields.indexOf(file.first);
    return api.graphqlUpload(
      query,
      variables: {
        ...vars,
        'fields': [
          for (var i = 0; i < list.length; i++) i == idx ? {...list[i], 'upload': null} : list[i],
        ],
      },
      fileVariable: 'fields.$idx.upload',
      bytes: file.first.bytes!,
      filename: file.first.filename ?? 'upload',
      mimeType: file.first.mimeType,
    );
  }

  // ------------------------------------------------------------------ writes: editorial operations first
  //
  // A site with the editorial operations of 6.0.15 (spec G1) is written through them, with the generated client.
  // A site without them (an older kernel, or the set switched off) is written through the GraphQL mutations, as
  // before. Field values of an existing draft are still written with GraphQL (`updateDraft`/`updateContent`):
  // the contract has no operation that writes fields into a draft.

  bool get usesRest => rest != null;

  /// Files go by signed upload when the site has the media upload operations and the editorial set.
  bool get _signedUploads => rest != null && signedUploads;

  static List<RestField> _restFields(List<FieldInput> fields) => [
        for (final f in fields)
          RestField(f.identifier, value: f.value, format: f.format, bytes: f.bytes, filename: f.filename, mimeType: f.mimeType),
      ];

  Future<void> _uploadFiles(int contentId, int version, List<FieldInput> fields, String? language) async {
    for (final f in fields.where((f) => f.isFile)) {
      await rest!.uploadIntoDraft(
        contentId: contentId,
        version: version,
        attribute: f.identifier,
        bytes: f.bytes!,
        filename: f.filename ?? 'upload',
        mimeType: f.mimeType,
        language: language,
        text: f.value,
      );
    }
  }

  Future<MutationResult> create({
    required int parentId,
    required String classIdentifier,
    required List<FieldInput> fields,
    String? language,
    required String remoteId,
    bool publish = false,
  }) async {
    final hasFiles = fields.any((f) => f.isFile);
    if (rest != null && (!hasFiles || _signedUploads)) {
      try {
        final r = await rest!.createContent(
          parentNodeId: parentId,
          classIdentifier: classIdentifier,
          fields: _restFields(fields),
          language: language,
          remoteId: remoteId,
          publish: publish && !hasFiles,
        );
        if (hasFiles && r.contentId != null && r.version != null) {
          await _uploadFiles(r.contentId!, r.version!, fields, language);
          if (publish) return await rest!.publish(r.contentId!, r.version!);
        }
        return r;
      } on ApiError catch (e) {
        // a required file field cannot be empty at creation: the multipart mutation carries the file at once
        if (!(hasFiles && e.kind == ApiErrorKind.badInput)) rethrow;
      }
    }
    final d = await _send(Gql.createContent, {
      'parentId': parentId,
      'classIdentifier': classIdentifier,
      'language': language,
      'remoteId': remoteId,
      'publish': publish,
    }, fields);
    return _result(d, 'createContent');
  }

  /// A new version from the published one. With the editorial operations and draft editing: a draft
  /// (editorialDraftsCreate), its fields (GraphQL updateDraft), its files (signed uploads); else updateContent.
  Future<MutationResult> update(int id, List<FieldInput> fields, {String? language, bool publish = false}) async {
    if (rest != null && draftEditing) {
      final version = await rest!.createDraft(id, language: language);
      final r = await updateDraft(id, version, fields, language: language);
      if (publish) return rest!.publish(id, version);
      return MutationResult(r.status, contentId: id, nodeId: r.nodeId, version: version);
    }
    final d = await _send(Gql.updateContent, {'id': id, 'language': language, 'publish': publish}, fields);
    return _result(d, 'updateContent');
  }

  Future<MutationResult> updateDraft(int id, int version, List<FieldInput> fields, {String? language}) async {
    if (_signedUploads && fields.any((f) => f.isFile)) {
      final text = fields.where((f) => !f.isFile).toList();
      MutationResult r = MutationResult('DRAFT', contentId: id, version: version);
      if (text.isNotEmpty) {
        r = _result(await _send(Gql.updateDraft, {'id': id, 'version': version, 'language': language}, text), 'updateDraft');
      }
      await _uploadFiles(id, version, fields, language);
      return MutationResult(r.status, contentId: id, nodeId: r.nodeId, version: version);
    }
    final d = await _send(Gql.updateDraft, {'id': id, 'version': version, 'language': language}, fields);
    return _result(d, 'updateDraft');
  }

  Future<MutationResult> translate(int id, String language, List<FieldInput> fields, {bool publish = false}) async {
    if (rest != null) return rest!.addTranslation(id, language, _restFields(fields), publish: publish);
    final d = await api.graphql(Gql.translateContent, variables: {
      'id': id,
      'language': language,
      'fields': fields.where((f) => !f.isFile).map((f) => f.toJson()).toList(),
      'publish': publish,
    });
    return _result(d, 'translateContent');
  }

  /// Publishes a draft. With [expectedVersion] a newer published version is a conflict (spec E3): the editorial
  /// operation has no such check, so the current version is read first.
  Future<MutationResult> publish(int id, int version, {int? expectedVersion}) async {
    if (rest != null) {
      if (expectedVersion != null) {
        final c = await contentVersion(id);
        final current = (c?['currentVersion'] as num?)?.toInt();
        if (current != null && current != expectedVersion) {
          throw ApiError(ApiErrorKind.conflict, code: 'CONFLICT', message: 'A newer version is published.');
        }
      }
      return rest!.publish(id, version);
    }
    final d = await api.graphql(Gql.publishDraft,
        variables: {'id': id, 'version': version, 'expectedVersion': expectedVersion});
    return _result(d, 'publishDraft');
  }

  Future<MutationResult> discard(int id, int version) async {
    if (rest != null) {
      await rest!.discard(id, version);
      return MutationResult('DELETED', contentId: id, version: version);
    }
    final d = await api.graphql(Gql.discardDraft, variables: {'id': id, 'version': version});
    return _result(d, 'discardDraft');
  }

  Future<String?> previewToken(int id, {int? version, String? language}) async {
    if (rest != null && version != null) return rest!.previewToken(id, version, language: language);
    final d = await api.graphql(Gql.createPreviewToken,
        variables: {'id': id, 'version': version, 'language': language, 'ttl': 1800});
    return (d['createPreviewToken'] as Map?)?['token'] as String?;
  }

  /// The drafts of the signed-in user on the whole site (spec G3); empty without the editorial operations.
  Future<List<Map<String, dynamic>>> myDrafts() async => rest == null ? const [] : rest!.myDrafts();

  Future<MutationResult> addLocation(int id, int parentId) async => rest != null
      ? rest!.addLocation(id, parentId)
      : _result(await api.graphql(Gql.addLocation, variables: {'id': id, 'parentId': parentId}), 'addLocation');

  Future<MutationResult> move(int nodeId, int newParentId) async => rest != null
      ? rest!.moveLocation(nodeId, newParentId)
      : _result(await api.graphql(Gql.moveContent, variables: {'nodeId': nodeId, 'newParentId': newParentId}), 'moveContent');

  Future<MutationResult> setHidden(int nodeId, bool hidden) async {
    if (rest != null) return rest!.setHidden(nodeId, hidden);
    return hidden
        ? _result(await api.graphql(Gql.hideContent, variables: {'nodeId': nodeId}), 'hideContent')
        : _result(await api.graphql(Gql.revealContent, variables: {'nodeId': nodeId}), 'revealContent');
  }

  Future<MutationResult> trashLocation(int nodeId) async => rest != null
      ? rest!.removeLocation(nodeId)
      : _result(await api.graphql(Gql.deleteLocation, variables: {'nodeId': nodeId, 'trash': true}), 'deleteContent');

  /// E4: an image object below [parentId]. With the editorial and media operations: create the object as a
  /// draft, send the file by signed upload with its alternative text, publish; else the uploadImage mutation.
  Future<MutationResult> uploadImage({
    required Uint8List bytes,
    required String filename,
    String? mimeType,
    required int parentId,
    String? name,
    String? alt,
    String? language,
    void Function(double)? onProgress,
  }) async {
    if (_signedUploads) {
      onProgress?.call(0.05);
      final r = await rest!.createContent(
        parentNodeId: parentId,
        classIdentifier: 'image',
        fields: [RestField('name', value: name ?? filename)],
        language: language,
        remoteId: 'app-upload-${DateTime.now().microsecondsSinceEpoch}',
      );
      onProgress?.call(0.3);
      await rest!.uploadIntoDraft(
        contentId: r.contentId!,
        version: r.version!,
        attribute: 'image',
        bytes: bytes,
        filename: filename,
        mimeType: mimeType,
        language: language,
        text: alt,
      );
      onProgress?.call(0.8);
      final p = await rest!.publish(r.contentId!, r.version!);
      onProgress?.call(1);
      return MutationResult(p.status, contentId: r.contentId, nodeId: r.nodeId, version: r.version);
    }
    final d = await api.graphqlUpload(
      Gql.uploadImage,
      variables: {'parentId': parentId, 'name': name, 'alt': alt, 'language': language, 'publish': true},
      fileVariable: 'file',
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
      onProgress: onProgress,
    );
    return _result(d, 'uploadImage');
  }

  // editorial feature set (E1, E7)
  Future<List<Map<String, dynamic>>> versions(int objectId, {String? status}) async {
    final j = await api.getSet('/editorial/objects/$objectId/versions', query: {'status': status, 'limit': 50});
    return _items(j);
  }

  Future<Map<String, dynamic>> diff(int objectId, int from, int to, {String? language}) =>
      api.getSet('/editorial/objects/$objectId/diff', query: {'from': from, 'to': to, 'language': language});

  Future<Map<String, dynamic>> newDraft(int objectId, {int? fromVersion, String? language}) =>
      api.sendSet('POST', '/editorial/objects/$objectId/drafts', body: {
        if (fromVersion != null) 'fromVersion': fromVersion,
        if (language != null) 'language': language,
      });

  Future<Map<String, dynamic>> discardVersion(int objectId, int version) =>
      api.sendSet('POST', '/editorial/objects/$objectId/versions/$version/discard');

  Future<Map<String, dynamic>> editing(int objectId) => api.getSet('/editorial/objects/$objectId/editing');

  Future<Map<String, dynamic>> lockAcquire(int objectId) => api.sendSet('POST', '/editorial/objects/$objectId/lock');

  Future<Map<String, dynamic>> lockRelease(int objectId) =>
      api.sendSet('POST', '/editorial/objects/$objectId/lock/release');
}

/// Admin operations (spec 5.2, A1-A6). Each is a feature-set operation; a set that is off answers 404.
class AdminOps {
  AdminOps(this.api);
  final SiteApi api;

  Future<Map<String, dynamic>> health() => api.getSet('/health/status');
  Future<Map<String, dynamic>> inbox({String? role}) =>
      api.getSet('/editorial/inbox', query: {'role': role, 'limit': 50});
  Future<Map<String, dynamic>> approve(int itemId, {String? comment}) =>
      api.sendSet('POST', '/editorial/approvals/$itemId/approve', body: {if (comment != null) 'comment': comment});
  Future<Map<String, dynamic>> reject(int itemId, {String? comment}) =>
      api.sendSet('POST', '/editorial/approvals/$itemId/reject', body: {if (comment != null) 'comment': comment});
  Future<Map<String, dynamic>> comment(int itemId, String text) =>
      api.sendSet('POST', '/editorial/approvals/$itemId/comments', body: {'text': text});

  Future<Map<String, dynamic>> notifications({String? state, int limit = 50}) =>
      api.getSet('/notifications/notifications', query: {'state': state, 'limit': limit});
  Future<int> unreadCount() async {
    final j = await api.getSet('/notifications/unread-count');
    return (j['count'] ?? j['unread'] ?? j['unreadCount'] ?? 0) as int;
  }

  Future<Map<String, dynamic>> markRead(Object id) => api.sendSet('POST', '/notifications/notifications/$id/read');
  Future<Map<String, dynamic>> markAllRead() => api.sendSet('POST', '/notifications/read-all');
  Future<Map<String, dynamic>> dismiss(Object id) => api.sendSet('DELETE', '/notifications/notifications/$id');

  Future<Map<String, dynamic>> users({String? q, int limit = 50}) =>
      api.getSet('/users', query: {'q': q, 'limit': limit});
  Future<Map<String, dynamic>> user(int id) => api.getSet('/users/$id');
  Future<Map<String, dynamic>> groups() => api.getSet('/users/groups');

  Future<Map<String, dynamic>> cacheStatus() => api.getSet('/cache/status');
  Future<Map<String, dynamic>> cachePurge(Map<String, dynamic> body) =>
      api.sendSet('POST', '/cache/purge', body: body);

  Future<Map<String, dynamic>> publishing() {
    final now = DateTime.now().toUtc();
    final from = now.subtract(const Duration(days: 7));
    return api.getSet('/analytics/publishing',
        query: {'from': from.toIso8601String(), 'to': now.toIso8601String()});
  }

  Future<Map<String, dynamic>> popular() => api.getSet('/analytics/popular', query: {'limit': 5});
}

List<Map<String, dynamic>> _items(Map<String, dynamic> j) {
  for (final k in ['items', 'versions', 'values', 'results']) {
    final v = j[k];
    if (v is List) return v.whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  }
  return const [];
}

/// The list in a feature-set answer, whatever its key is.
List<Map<String, dynamic>> itemsOf(Map<String, dynamic> j) => _items(j);
