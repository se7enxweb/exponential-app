// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';

import 'cache_store_memory.dart' if (dart.library.io) 'cache_store_io.dart' as impl;

/// One stored HTTP answer (spec section 8).
class CacheEntry {
  CacheEntry({
    required this.body,
    required this.fetchedAt,
    this.etag,
    this.contentType,
    this.pinned = false,
  });

  final List<int> body;
  final DateTime fetchedAt;
  final String? etag;
  final String? contentType;
  bool pinned;

  int get size => body.length;

  Map<String, dynamic> metaJson() => {
        'fetchedAt': fetchedAt.toIso8601String(),
        'etag': etag,
        'contentType': contentType,
        'pinned': pinned,
        'size': body.length,
      };

  static CacheEntry fromParts(Map<String, dynamic> meta, List<int> body) => CacheEntry(
        body: body,
        fetchedAt: DateTime.tryParse(meta['fetchedAt'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
        etag: meta['etag'] as String?,
        contentType: meta['contentType'] as String?,
        pinned: meta['pinned'] as bool? ?? false,
      );
}

/// A key/value store for cached answers with a size budget and LRU eviction of unpinned entries.
abstract class CacheStore {
  Future<CacheEntry?> get(String key);
  Future<void> put(String key, CacheEntry entry);
  Future<void> remove(String key);
  Future<void> setPinned(String key, bool pinned);
  Future<int> totalBytes();
  Future<List<String>> keys({String? prefix});
  Future<void> clear({String? prefix, bool keepPinned = false});

  /// Removes the least recently fetched unpinned entries until the store is below [maxBytes].
  Future<void> evict(int maxBytes);

  static CacheStore create(String namespace) => impl.createStore(namespace);
}

/// A safe file name for a cache key.
String cacheFileName(String key) => base64Url.encode(utf8.encode(key)).replaceAll('=', '');
