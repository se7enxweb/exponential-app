// SPDX-License-Identifier: GPL-2.0-or-later
import 'cache_store.dart';

CacheStore createStore(String namespace) => MemoryCacheStore();

/// In-memory store: used on the web (the browser's own HTTP cache sits underneath) and in tests.
class MemoryCacheStore implements CacheStore {
  final Map<String, CacheEntry> _entries = {};

  @override
  Future<CacheEntry?> get(String key) async => _entries[key];

  @override
  Future<void> put(String key, CacheEntry entry) async {
    final old = _entries[key];
    if (old != null && old.pinned) entry.pinned = true;
    _entries[key] = entry;
  }

  @override
  Future<void> remove(String key) async => _entries.remove(key);

  @override
  Future<void> setPinned(String key, bool pinned) async => _entries[key]?.pinned = pinned;

  @override
  Future<int> totalBytes() async => _entries.values.fold<int>(0, (a, e) => a + e.size);

  @override
  Future<List<String>> keys({String? prefix}) async =>
      _entries.keys.where((k) => prefix == null || k.startsWith(prefix)).toList();

  @override
  Future<void> clear({String? prefix, bool keepPinned = false}) async {
    _entries.removeWhere((k, e) => (prefix == null || k.startsWith(prefix)) && !(keepPinned && e.pinned));
  }

  @override
  Future<void> evict(int maxBytes) async {
    var total = await totalBytes();
    if (total <= maxBytes) return;
    final unpinned = _entries.entries.where((e) => !e.value.pinned).toList()
      ..sort((a, b) => a.value.fetchedAt.compareTo(b.value.fetchedAt));
    for (final e in unpinned) {
      if (total <= maxBytes) break;
      total -= e.value.size;
      _entries.remove(e.key);
    }
  }
}
