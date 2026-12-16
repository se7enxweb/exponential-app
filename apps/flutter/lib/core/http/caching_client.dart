// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';

import 'package:http/http.dart' as http;

import '../storage/cache_store.dart';

/// How a [CachingClient] answers a GET.
enum CacheMode {
  /// Ask the network with `If-None-Match`; a 304 is answered from the store; a network failure falls back to the
  /// store (header `x-exp-cache: offline`).
  networkFirst,

  /// Answer only from the store; 504 when nothing is stored. Used to paint a screen at once (spec 8).
  cacheOnly,
}

/// Supplies the credentials of every request and refreshes them once after a 401.
abstract class AuthHeaderSource {
  /// `Bearer ...`, or null for anonymous requests.
  Future<String?> authorization();

  /// Called after a 401 `expired_token`/`invalid_token`; true when a new credential is available.
  Future<bool> refresh();

  /// A stable id of the current principal, part of the cache key so users never share private answers.
  String get principal;
}

/// An http client with an ETag cache below every API call (core REST and feature sets). Only GETs are cached;
/// other methods pass through untouched.
class CachingClient extends http.BaseClient {
  CachingClient({
    required this.store,
    required this.namespace,
    this.mode = CacheMode.networkFirst,
    this.auth,
    http.Client? inner,
    this.maxBytes = 200 * 1024 * 1024,
    this.extraHeaders = const {},
    this.timeout = const Duration(seconds: 20),
  }) : _inner = inner ?? http.Client();

  final CacheStore store;
  final String namespace;
  final CacheMode mode;
  final AuthHeaderSource? auth;
  final http.Client _inner;
  final int maxBytes;
  final Map<String, String> extraHeaders;
  final Duration timeout;

  /// Builds a client with the same store and credentials but another mode.
  CachingClient withMode(CacheMode m) => CachingClient(
        store: store,
        namespace: namespace,
        mode: m,
        auth: auth,
        inner: _inner,
        maxBytes: maxBytes,
        extraHeaders: extraHeaders,
        timeout: timeout,
      );

  String keyFor(Uri url) => '$namespace|${auth?.principal ?? 'anonymous'}|GET ${url.toString()}';

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    extraHeaders.forEach((k, v) => request.headers.putIfAbsent(k, () => v));
    final isGet = request.method.toUpperCase() == 'GET';
    if (!isGet) return _sendAuthed(request);

    final key = keyFor(request.url);
    final cached = await store.get(key);
    if (mode == CacheMode.cacheOnly) {
      if (cached == null) return _synthetic(request, 504, const [], {'x-exp-cache': 'miss'});
      return _fromEntry(request, cached, 'hit');
    }
    if (cached?.etag != null) request.headers['If-None-Match'] = cached!.etag!;
    http.StreamedResponse response;
    try {
      response = await _sendAuthed(request).timeout(timeout);
    } on Object {
      if (cached != null) return _fromEntry(request, cached, 'offline');
      rethrow;
    }
    if (response.statusCode == 304 && cached != null) {
      await response.stream.drain<void>();
      final refreshed = CacheEntry(
        body: cached.body,
        fetchedAt: DateTime.now(),
        etag: cached.etag,
        contentType: cached.contentType,
        pinned: cached.pinned,
      );
      await store.put(key, refreshed);
      return _fromEntry(request, refreshed, 'revalidated');
    }
    if (response.statusCode == 200) {
      final bytes = await response.stream.toBytes();
      final etag = response.headers['etag'];
      final noStore = (response.headers['cache-control'] ?? '').contains('no-store');
      if (!noStore) {
        await store.put(
          key,
          CacheEntry(
            body: bytes,
            fetchedAt: DateTime.now(),
            etag: etag,
            contentType: response.headers['content-type'],
          ),
        );
        unawaited(store.evict(maxBytes));
      }
      return http.StreamedResponse(
        Stream.value(bytes),
        200,
        contentLength: bytes.length,
        request: request,
        headers: {...response.headers, 'x-exp-cache': 'miss'},
        reasonPhrase: response.reasonPhrase,
      );
    }
    return response;
  }

  Future<http.StreamedResponse> _sendAuthed(http.BaseRequest request) async {
    final a = auth;
    if (a == null) return _inner.send(request);
    final header = await a.authorization();
    if (header != null) request.headers['Authorization'] = header;
    if (request is! http.Request && request is! http.MultipartRequest) return _inner.send(request);
    final copy = _copy(request);
    final response = await _inner.send(request);
    if (response.statusCode != 401 || header == null || copy == null) return response;
    await response.stream.drain<void>();
    if (!await a.refresh()) return _synthetic(request, 401, '{"error":"invalid_token"}'.codeUnits, const {});
    final again = await a.authorization();
    if (again != null) copy.headers['Authorization'] = again;
    return _inner.send(copy);
  }

  /// A request can be sent only once; keep a copy for the retry after a refresh.
  http.BaseRequest? _copy(http.BaseRequest r) {
    if (r is http.Request) {
      final c = http.Request(r.method, r.url)
        ..headers.addAll(r.headers)
        ..followRedirects = r.followRedirects
        ..persistentConnection = r.persistentConnection;
      if (r.bodyBytes.isNotEmpty) c.bodyBytes = r.bodyBytes;
      return c;
    }
    if (r is http.MultipartRequest) {
      // Files are streams and cannot be replayed; uploads refresh the token before they start instead.
      return null;
    }
    return null;
  }

  http.StreamedResponse _fromEntry(http.BaseRequest request, CacheEntry e, String how) => _synthetic(
        request,
        200,
        e.body,
        {
          'content-type': e.contentType ?? 'application/json',
          if (e.etag != null) 'etag': e.etag!,
          'x-exp-cache': how,
          'x-exp-fetched-at': e.fetchedAt.toIso8601String(),
        },
      );

  http.StreamedResponse _synthetic(http.BaseRequest request, int status, List<int> body, Map<String, String> headers) =>
      http.StreamedResponse(Stream.value(body), status, contentLength: body.length, request: request, headers: headers);

  @override
  void close() => _inner.close();
}
