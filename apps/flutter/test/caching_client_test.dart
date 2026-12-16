// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';

import 'package:exponential_app/core/http/caching_client.dart';
import 'package:exponential_app/core/storage/cache_store.dart';
import 'package:exponential_app/core/storage/cache_store_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Auth implements AuthHeaderSource {
  String token = 'old';
  int refreshes = 0;
  @override
  Future<String?> authorization() async => 'Bearer $token';
  @override
  Future<bool> refresh() async {
    refreshes++;
    token = 'new';
    return true;
  }

  @override
  String get principal => '7';
}

void main() {
  final url = Uri.parse('https://s.example/api/content/v1/locations/2');

  test('stores 200, revalidates with If-None-Match, answers 304 from the store', () async {
    var calls = 0;
    final inner = MockClient((r) async {
      calls++;
      if (r.headers['If-None-Match'] == 'W/"1"') return http.Response('', 304);
      return http.Response(jsonEncode({'id': 1}), 200, headers: {'etag': 'W/"1"', 'content-type': 'application/json'});
    });
    final c = CachingClient(store: MemoryCacheStore(), namespace: 's', inner: inner);
    final a = await c.get(url);
    expect(a.statusCode, 200);
    expect(a.headers['x-exp-cache'], 'miss');
    final b = await c.get(url);
    expect(b.statusCode, 200);
    expect(b.headers['x-exp-cache'], 'revalidated');
    expect(jsonDecode(b.body), {'id': 1});
    expect(calls, 2);
  });

  test('offline falls back to the store; cacheOnly never touches the network', () async {
    final store = MemoryCacheStore();
    var online = true;
    final inner = MockClient((r) async {
      if (!online) throw http.ClientException('offline');
      return http.Response('{"x":1}', 200, headers: {'etag': '"e"'});
    });
    final c = CachingClient(store: store, namespace: 's', inner: inner);
    await c.get(url);
    online = false;
    final r = await c.get(url);
    expect(r.headers['x-exp-cache'], 'offline');
    final co = c.withMode(CacheMode.cacheOnly);
    expect((await co.get(url)).headers['x-exp-cache'], 'hit');
    expect((await co.get(Uri.parse('https://s.example/other'))).statusCode, 504);
  });

  test('refreshes the token once after a 401 and repeats the request', () async {
    final auth = _Auth();
    final inner = MockClient((r) async =>
        r.headers['Authorization'] == 'Bearer new' ? http.Response('{}', 200) : http.Response('{"error":"expired_token"}', 401));
    final c = CachingClient(store: MemoryCacheStore(), namespace: 's', inner: inner, auth: auth);
    final r = await c.post(url, body: '{}');
    expect(r.statusCode, 200);
    expect(auth.refreshes, 1);
  });

  test('the user is part of the cache key', () {
    final c = CachingClient(store: MemoryCacheStore(), namespace: 's', auth: _Auth());
    expect(c.keyFor(url), startsWith('s|7|GET '));
  });

  test('eviction keeps pinned entries', () async {
    final s = MemoryCacheStore();
    await s.put('a', CacheEntry(body: List.filled(100, 1), fetchedAt: DateTime(2020), pinned: true));
    await s.put('b', CacheEntry(body: List.filled(100, 1), fetchedAt: DateTime(2021)));
    await s.put('c', CacheEntry(body: List.filled(100, 1), fetchedAt: DateTime(2022)));
    await s.evict(150);
    expect(await s.keys(), ['a']);
  });
}
