// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:exponentialcms_client/api.dart' as exp;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../config/app_config.dart';
import '../http/caching_client.dart';
import 'errors.dart';
import 'models.dart';

/// Everything the app asks one site (spec section 5). Reads of the core contract go through the generated
/// `exponentialcms_client`; writes through GraphQL; admin data through feature-set operations.
class SiteApi {
  SiteApi({required this.site, required CachingClient client, this.imageAliases = 'small,large'})
      : _net = client,
        _cache = client.withMode(CacheMode.cacheOnly) {
    _core = exp.ApiClient(basePath: site.apiBase.toString())..client = _net;
    _coreCached = exp.ApiClient(basePath: site.apiBase.toString())..client = _cache;
  }

  final SiteEntry site;
  final String imageAliases;
  final CachingClient _net;
  final CachingClient _cache;
  late final exp.ApiClient _core;
  late final exp.ApiClient _coreCached;

  exp.ContentApi _content(bool cached) => exp.ContentApi(cached ? _coreCached : _core);

  /// The generated client of the contract (editorial, media and the other operation sets of 6.0.15).
  exp.ApiClient get core => _core;

  /// The JSON body of an answer of the generated client, or the [ApiError] it stands for.
  Map<String, dynamic> json(http.Response r) => _decode(r);

  /// Sends a file to a signed upload address (spec G1: the signature is the permission, so no credential).
  Future<void> putSigned(String url, Map<String, String> headers, List<int> bytes, {http.Client? client}) async {
    final c = client ?? http.Client();
    final r = await c.put(Uri.parse(url), headers: headers, body: bytes);
    if (r.statusCode < 200 || r.statusCode >= 300) throw _error(r);
  }

  // ---------------------------------------------------------------- core contract (Reader)

  Future<Fetched<Map<String, dynamic>>> version({bool cached = false}) async =>
      _json(await exp.ContractApi(cached ? _coreCached : _core).getVersionWithHttpInfo());

  Future<Fetched<Item>> location(int id, {bool cached = false, String? lang}) async {
    final r = await _content(cached).getLocationWithHttpInfo(id, lang: lang, imageAliases: imageAliases);
    return _map(r, (j) => Item(j));
  }

  Future<Fetched<Item>> content(int id, {bool cached = false, String? lang}) async {
    final r = await _content(cached).getContentWithHttpInfo(id, lang: lang, imageAliases: imageAliases);
    return _map(r, (j) => Item(j));
  }

  /// The content at a URL alias ("/" is the front page). Sends `urlAlias` (6.0.15, wins when both are given) and
  /// the deprecated `path`, which kernels before 6.0.15 still require (spec G13).
  Future<Fetched<Item>> resolve(String path, {bool cached = false}) async {
    final url = Uri.parse('${site.apiBase}/resolve')
        .replace(queryParameters: {'urlAlias': path, 'path': path, 'imageAliases': imageAliases});
    final r = await (cached ? _cache : _net).get(url, headers: {'Accept': 'application/json'});
    return _map(r, (j) => Item(j));
  }

  Future<Fetched<ItemPage>> children(int locationId,
      {bool cached = false, int limit = 25, int? offset, String? cursor, String? sort, String? order, String? classes}) async {
    final r = await _content(cached).listChildrenWithHttpInfo(locationId,
        imageAliases: imageAliases, limit: limit, offset: offset, cursor: cursor, sort: sort, order: order, class_: classes);
    return _map(r, _page);
  }

  Future<Fetched<ItemPage>> search(String q,
      {bool cached = false, String? classes, int? parentLocationId, int limit = 25, String? cursor, int? offset}) async {
    final r = await _content(cached).searchWithHttpInfo(q,
        class_: classes,
        parentLocationId: parentLocationId,
        imageAliases: imageAliases,
        limit: limit,
        cursor: cursor,
        offset: offset);
    return _map(r, _page);
  }

  Future<List<ClassInfo>> classes() async {
    final r = await exp.ClassesApi(_core).listClassesWithHttpInfo();
    final j = _decode(r);
    return (j['items'] as List? ?? const []).whereType<Map>().map((m) => ClassInfo(m.cast<String, dynamic>())).toList();
  }

  Future<ClassInfo> classInfo(String identifier) async {
    final r = await exp.ClassesApi(_core).getClassWithHttpInfo(identifier);
    return ClassInfo(_decode(r));
  }

  // ---------------------------------------------------------------- feature sets

  Uri setUrl(String path, [Map<String, Object?>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v == null) return;
      q[k] = v is List ? v.join(',') : '$v';
    });
    return Uri.parse('${site.apiBase}$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<Map<String, dynamic>> getSet(String path, {Map<String, Object?>? query, bool cached = false}) async {
    final r = await (cached ? _cache : _net).get(setUrl(path, query), headers: {'Accept': 'application/json'});
    return _decode(r);
  }

  Future<Map<String, dynamic>> sendSet(String method, String path, {Object? body}) async {
    final req = http.Request(method, setUrl(path))
      ..headers['Accept'] = 'application/json'
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(body ?? const {});
    final r = await http.Response.fromStream(await _net.send(req));
    if (r.statusCode == 204 || r.body.isEmpty) {
      if (r.statusCode >= 400) throw _error(r);
      return const {};
    }
    return _decode(r);
  }

  /// The operations this request may call (spec 15); an empty set list when the operations set is off.
  Future<Set<String>> operationIds() async {
    try {
      final j = await getSet('/operations');
      return (j['operations'] as List? ?? const [])
          .whereType<Map>()
          .map((o) => o['id'] as String? ?? '')
          .where((s) => s.isNotEmpty)
          .toSet();
    } on ApiError catch (e) {
      if (e.kind == ApiErrorKind.notFound || e.kind == ApiErrorKind.forbidden || e.kind == ApiErrorKind.disabled) {
        return const {};
      }
      rethrow;
    }
  }

  /// `access.check`: module/function → yes, limited, no.
  Future<Map<String, String>> accessCheck(List<String> functions) async {
    final j = await getSet('/access/check', query: {'functions': functions});
    final out = <String, String>{};
    for (final i in (j['items'] as List? ?? const []).whereType<Map>()) {
      out['${i['module']}/${i['function']}'] = '${i['access']}';
    }
    return out;
  }

  // ---------------------------------------------------------------- GraphQL

  Future<Map<String, dynamic>> graphql(String query, {Map<String, dynamic>? variables}) async {
    final r = await _net.post(
      site.graphql,
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: jsonEncode({'query': query, if (variables != null) 'variables': variables}),
    );
    return _graphqlAnswer(r);
  }

  /// A GraphQL multipart request with one file in variable [fileVariable].
  Future<Map<String, dynamic>> graphqlUpload(
    String query, {
    required Map<String, dynamic> variables,
    required String fileVariable,
    required Uint8List bytes,
    required String filename,
    String? mimeType,
    void Function(double progress)? onProgress,
  }) async {
    final req = http.MultipartRequest('POST', site.graphql)
      ..fields['operations'] = jsonEncode({
        'query': query,
        'variables': fileVariable.contains('.') ? variables : {...variables, fileVariable: null},
      })
      ..fields['map'] = jsonEncode({
        '0': ['variables.$fileVariable'],
      })
      ..files.add(http.MultipartFile.fromBytes('0', bytes,
          filename: filename, contentType: mimeType != null ? MediaType.parse(mimeType) : null));
    onProgress?.call(0.05);
    final r = await http.Response.fromStream(await _net.send(req));
    onProgress?.call(1);
    return _graphqlAnswer(r);
  }

  Map<String, dynamic> _graphqlAnswer(http.Response r) {
    if (r.statusCode != 200) throw _error(r);
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final errors = j['errors'];
    if (errors is List && errors.isNotEmpty) {
      final first = errors.first as Map;
      final ext = first['extensions'];
      final code = ext is Map ? ext['code'] as String? : null;
      final msg = first['message'] as String?;
      // A mutation this site's schema does not have (updateDraft and discardDraft need graphql.ini
      // DraftEditing=enabled) is switched off there, not bad input: callers fall back or explain it.
      final missing = code == 'VALIDATION' && msg != null && RegExp(r'^Cannot query field ".+" on type "Mutation"').hasMatch(msg);
      throw ApiError(missing ? ApiErrorKind.disabled : ApiError.kindFor(null, code),
          code: code, message: msg, field: ApiError.fieldFromMessage(msg), requestId: r.headers['x-request-id']);
    }
    return (j['data'] as Map?)?.cast<String, dynamic>() ?? const {};
  }

  // ---------------------------------------------------------------- helpers

  ItemPage _page(Map<String, dynamic> j) {
    final links = j['links'];
    return ItemPage(
      (j['items'] as List? ?? const []).whereType<Map>().map((m) => Item(m.cast<String, dynamic>())).toList(),
      nextCursor: j['nextCursor'] as String?,
      next: links is Map ? links['next'] as String? : null,
    );
  }

  Fetched<T> _map<T>(http.Response r, T Function(Map<String, dynamic>) f) {
    final f0 = _json(r);
    return Fetched(f(f0.value), f0.freshness);
  }

  Fetched<Map<String, dynamic>> _json(http.Response r) {
    final how = r.headers['x-exp-cache'];
    return Fetched(
      _decode(r),
      Freshness(
        fromCache: how == 'hit' || how == 'offline',
        offline: how == 'offline',
        fetchedAt: DateTime.tryParse(r.headers['x-exp-fetched-at'] ?? ''),
      ),
    );
  }

  Map<String, dynamic> _decode(http.Response r) {
    if (r.statusCode < 200 || r.statusCode >= 300) throw _error(r);
    final body = utf8.decode(r.bodyBytes);
    final j = jsonDecode(body);
    if (j is Map<String, dynamic>) return j;
    if (j is List) return {'items': j};
    return const {};
  }

  ApiError _error(http.Response r) {
    String? code;
    String? message;
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map) {
        code = (j['code'] ?? j['error']) as String?;
        message = (j['detail'] ?? j['message'] ?? j['title']) as String?;
        final errs = j['errors'];
        if (errs is List && errs.isNotEmpty && errs.first is Map) {
          message ??= (errs.first as Map)['message'] as String?;
          final ext = (errs.first as Map)['extensions'];
          if (ext is Map) code ??= ext['code'] as String?;
        }
      }
    } catch (_) {}
    final ra = int.tryParse(r.headers['retry-after'] ?? '');
    return ApiError(
      ApiError.kindFor(r.statusCode, code),
      status: r.statusCode,
      code: code,
      message: message,
      requestId: r.headers['x-request-id'],
      retryAfter: ra != null ? Duration(seconds: ra) : null,
    );
  }

  /// Wraps network failures (no connection, timeouts) into [ApiError] of kind network.
  static Future<T> guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on ApiError {
      rethrow;
    } on TimeoutException {
      throw ApiError(ApiErrorKind.network);
    } on http.ClientException catch (e) {
      throw ApiError(ApiErrorKind.network, message: e.message);
    } on FormatException catch (e) {
      throw ApiError(ApiErrorKind.server, message: e.message);
    } catch (e) {
      final s = e.toString();
      if (s.contains('SocketException') || s.contains('XMLHttpRequest') || s.contains('Failed host lookup')) {
        throw ApiError(ApiErrorKind.network, message: s);
      }
      rethrow;
    }
  }
}
