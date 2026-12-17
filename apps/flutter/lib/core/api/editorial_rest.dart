// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:typed_data';

import 'package:exponentialcms_client/api.dart' as exp;
import 'package:http/http.dart' as http;

import 'errors.dart';
import 'models.dart';
import 'site_api.dart';

/// What the editorial operations of a site offer (`GET /editorial/capabilities`, Exponential 6.0.15); null when the
/// site has no editorial set (an older kernel, or the set switched off), so the app uses GraphQL.
class EditorialCapabilities {
  const EditorialCapabilities({
    this.mutationsEnabled = true,
    this.draftEditing = false,
    this.editLocks = false,
    this.maxUploadSize = 0,
    this.languages = const [],
  });

  final bool mutationsEnabled;
  final bool draftEditing;
  final bool editLocks;
  final int maxUploadSize;
  final List<String> languages;

  factory EditorialCapabilities.fromJson(Map<String, dynamic> j) => EditorialCapabilities(
        mutationsEnabled: j['mutationsEnabled'] as bool? ?? true,
        draftEditing: j['draftEditing'] as bool? ?? false,
        editLocks: j['editLocks'] as bool? ?? false,
        maxUploadSize: (j['maxUploadSize'] as num?)?.toInt() ?? 0,
        languages: (j['languages'] as List?)?.whereType<String>().toList() ?? const [],
      );
}

/// One field to write (`EditorialField`): a value in the datatype's string format, or a file.
class RestField {
  RestField(this.identifier, {this.value, this.format, this.bytes, this.filename, this.mimeType});
  final String identifier;
  final String? value;
  final String? format;
  final Uint8List? bytes;
  final String? filename;
  final String? mimeType;
  bool get isFile => bytes != null;
}

/// The editorial and media operations of the contract (spec G1, resolved in 6.0.15), through the generated
/// `exponentialcms_client` 0.0.3. Answers are read as JSON so a newer server's extra values never break the app.
class EditorialRest {
  EditorialRest(this.api, {http.Client? uploadClient}) : _upload = uploadClient;
  final SiteApi api;
  final http.Client? _upload;

  exp.EditorialApi get _ed => exp.EditorialApi(api.core);
  exp.MediaApi get _media => exp.MediaApi(api.core);

  /// The site's editorial capabilities, or null when the site has no editorial operations (404, 403, disabled).
  static Future<EditorialCapabilities?> probe(SiteApi api) async {
    try {
      final r = await exp.EditorialApi(api.core).editorialCapabilitiesWithHttpInfo();
      if (r.statusCode == 404 || r.statusCode == 403 || r.statusCode == 405) return null;
      return EditorialCapabilities.fromJson(api.json(r));
    } on ApiError {
      return null;
    }
  }

  static exp.EditorialField _field(RestField f) => exp.EditorialField(
        identifier: f.identifier,
        value: f.value,
        format: switch (f.format) {
          'HTML' => exp.EditorialFieldFormatEnum.HTML,
          'TEXT' => exp.EditorialFieldFormatEnum.TEXT,
          _ => null,
        },
      );

  static MutationResult _result(Map<String, dynamic> j) => MutationResult(
        '${j['status'] ?? 'DONE'}'.toUpperCase(),
        contentId: (j['contentId'] as num?)?.toInt() ?? (j['objectId'] as num?)?.toInt(),
        nodeId: (j['nodeId'] as num?)?.toInt(),
        version: (j['version'] as num?)?.toInt(),
      );

  Future<MutationResult> createContent({
    required int parentNodeId,
    required String classIdentifier,
    required List<RestField> fields,
    String? language,
    required String remoteId,
    bool publish = false,
  }) async {
    final r = await _ed.editorialContentCreateWithHttpInfo(exp.EditorialContentCreateRequest(
      parentNodeId: parentNodeId,
      classIdentifier: classIdentifier,
      fields: fields.where((f) => !f.isFile).map(_field).toList(),
      language: language,
      remoteId: remoteId,
      publish: publish,
    ));
    return _result(api.json(r));
  }

  /// A new draft of an object from its current version (or [fromVersion]); answers the draft's version.
  Future<int> createDraft(int objectId, {String? language, int? fromVersion}) async {
    final r = await _ed.editorialDraftsCreateWithHttpInfo(objectId,
        editorialDraftsCreateRequest: exp.EditorialDraftsCreateRequest(language: language, fromVersion: fromVersion));
    final j = api.json(r);
    return (j['version'] as num).toInt();
  }

  Future<MutationResult> publish(int objectId, int version) async {
    final r = await _ed.editorialDraftsPublishWithHttpInfo(objectId, version);
    final j = api.json(r);
    return _result({...j, 'contentId': j['objectId'] ?? objectId});
  }

  Future<void> discard(int objectId, int version) async {
    api.json(await _ed.editorialDraftsDiscardWithHttpInfo(objectId, version));
  }

  Future<String?> previewToken(int objectId, int version, {String? language, int ttl = 1800}) async {
    final r = await _ed.editorialPreviewTokenWithHttpInfo(objectId, version,
        editorialPreviewTokenRequest: exp.EditorialPreviewTokenRequest(language: language, ttl: ttl));
    return api.json(r)['token'] as String?;
  }

  Future<List<Map<String, dynamic>>> myDrafts({int limit = 50, int offset = 0}) async {
    final r = await _ed.editorialMyDraftsWithHttpInfo(limit: limit, offset: offset);
    return ((api.json(r)['items'] as List?) ?? const []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  }

  Future<MutationResult> addTranslation(int objectId, String language, List<RestField> fields, {bool publish = false}) async {
    final r = await _ed.editorialTranslationAddWithHttpInfo(objectId, language,
        editorialTranslationAddRequest: exp.EditorialTranslationAddRequest(
            fields: fields.where((f) => !f.isFile).map(_field).toList(), publish: publish));
    return _result({...api.json(r), 'contentId': objectId});
  }

  Future<MutationResult> addLocation(int objectId, int parentNodeId) async => _result(api.json(
      await _ed.editorialLocationAddWithHttpInfo(objectId, exp.EditorialLocationAddRequest(parentNodeId: parentNodeId))));

  Future<MutationResult> moveLocation(int nodeId, int newParentNodeId) async => _result(api.json(
      await _ed.editorialLocationMoveWithHttpInfo(nodeId, exp.EditorialLocationMoveRequest(newParentNodeId: newParentNodeId))));

  Future<MutationResult> setHidden(int nodeId, bool hidden) async => _result(api.json(hidden
      ? await _ed.editorialLocationHideWithHttpInfo(nodeId)
      : await _ed.editorialLocationRevealWithHttpInfo(nodeId)));

  Future<MutationResult> removeLocation(int nodeId) async => _result(api.json(await _ed.editorialLocationRemoveWithHttpInfo(nodeId,
      editorialLocationRemoveRequest: exp.EditorialLocationRemoveRequest(moveToTrash: true))));

  /// A file into a field of a draft by a signed address (media.upload.sign, PUT, media.upload.commit).
  Future<void> uploadIntoDraft({
    required int contentId,
    required int version,
    required String attribute,
    required Uint8List bytes,
    required String filename,
    String? mimeType,
    String? language,
    String? text,
  }) async {
    final signed = api.json(await _media.mediaUploadSignWithHttpInfo(exp.MediaUploadSignRequest(
      contentId: contentId,
      version: version,
      attribute: attribute,
      name: filename,
      size: bytes.length,
      type: mimeType,
      language: language,
    )));
    final upload = (signed['upload'] as Map?)?.cast<String, dynamic>() ?? const {};
    final uploadId = upload['uploadId'] as String?;
    final url = signed['url'] as String?;
    if (uploadId == null || url == null) throw ApiError(ApiErrorKind.server, message: 'No signed upload address.');
    final headers = ((signed['headers'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', '$v'));
    await api.putSigned(url, headers, bytes, client: _upload);
    api.json(await _media.mediaUploadCommitWithHttpInfo(uploadId,
        mediaUploadCommitRequest: exp.MediaUploadCommitRequest(text: text)));
  }
}
