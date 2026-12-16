// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'cache_store.dart';

CacheStore createStore(String namespace) => FileCacheStore(namespace);

/// Files below the app's cache directory: `<key>.body` and `<key>.meta` (JSON). An index in memory keeps the
/// metadata so eviction does not read every file.
class FileCacheStore implements CacheStore {
  FileCacheStore(this.namespace);

  final String namespace;
  Directory? _dir;
  Map<String, Map<String, dynamic>>? _index;

  Future<Directory> _root() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/cache/$namespace');
    await d.create(recursive: true);
    return _dir = d;
  }

  Future<Map<String, Map<String, dynamic>>> _idx() async {
    if (_index != null) return _index!;
    final d = await _root();
    final idx = <String, Map<String, dynamic>>{};
    await for (final f in d.list()) {
      if (f is File && f.path.endsWith('.meta')) {
        try {
          final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
          final key = m['key'] as String?;
          if (key != null) idx[key] = m;
        } catch (_) {
          // a broken meta file is ignored and overwritten later
        }
      }
    }
    return _index = idx;
  }

  Future<File> _file(String key, String ext) async => File('${(await _root()).path}/${cacheFileName(key)}.$ext');

  @override
  Future<CacheEntry?> get(String key) async {
    final idx = await _idx();
    final meta = idx[key];
    if (meta == null) return null;
    final f = await _file(key, 'body');
    if (!await f.exists()) {
      idx.remove(key);
      return null;
    }
    return CacheEntry.fromParts(meta, await f.readAsBytes());
  }

  @override
  Future<void> put(String key, CacheEntry entry) async {
    final idx = await _idx();
    if (idx[key]?['pinned'] == true) entry.pinned = true;
    final meta = {...entry.metaJson(), 'key': key};
    await (await _file(key, 'body')).writeAsBytes(entry.body, flush: false);
    await (await _file(key, 'meta')).writeAsString(jsonEncode(meta));
    idx[key] = meta;
  }

  @override
  Future<void> remove(String key) async {
    final idx = await _idx();
    idx.remove(key);
    for (final ext in ['body', 'meta']) {
      final f = await _file(key, ext);
      if (await f.exists()) await f.delete();
    }
  }

  @override
  Future<void> setPinned(String key, bool pinned) async {
    final idx = await _idx();
    final meta = idx[key];
    if (meta == null) return;
    meta['pinned'] = pinned;
    await (await _file(key, 'meta')).writeAsString(jsonEncode(meta));
  }

  @override
  Future<int> totalBytes() async =>
      (await _idx()).values.fold<int>(0, (a, m) => a + ((m['size'] as int?) ?? 0));

  @override
  Future<List<String>> keys({String? prefix}) async =>
      (await _idx()).keys.where((k) => prefix == null || k.startsWith(prefix)).toList();

  @override
  Future<void> clear({String? prefix, bool keepPinned = false}) async {
    final idx = await _idx();
    final doomed = idx.entries
        .where((e) => (prefix == null || e.key.startsWith(prefix)) && !(keepPinned && e.value['pinned'] == true))
        .map((e) => e.key)
        .toList();
    for (final k in doomed) {
      await remove(k);
    }
  }

  @override
  Future<void> evict(int maxBytes) async {
    final idx = await _idx();
    var total = await totalBytes();
    if (total <= maxBytes) return;
    final unpinned = idx.entries.where((e) => e.value['pinned'] != true).toList()
      ..sort((a, b) => (a.value['fetchedAt'] as String? ?? '').compareTo(b.value['fetchedAt'] as String? ?? ''));
    for (final e in unpinned) {
      if (total <= maxBytes) break;
      total -= (e.value['size'] as int?) ?? 0;
      await remove(e.key);
    }
  }
}
