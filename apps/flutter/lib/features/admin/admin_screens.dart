// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/operations.dart';
import '../../core/api/site_api.dart';
import '../../core/app_state.dart';
import '../../design/theme.dart';
import '../../widgets/common.dart';
import '../editor/pickers.dart';

/// Loads one feature-set answer; shows the feature-off card when the operation is not listed.
class _SetLoader extends StatefulWidget {
  const _SetLoader({super.key, required this.op, required this.setting, required this.load, required this.builder});
  final String op;
  final String setting;
  final Future<Map<String, dynamic>> Function(AppState app) load;
  final Widget Function(BuildContext context, Map<String, dynamic> data, Future<void> Function() reload) builder;

  @override
  State<_SetLoader> createState() => _SetLoaderState();
}

class _SetLoaderState extends State<_SetLoader> {
  Map<String, dynamic>? _data;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final app = context.app;
    if (!app.caps.has(widget.op)) return;
    try {
      final d = await SiteApi.guard(() => widget.load(app));
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!context.app.caps.has(widget.op)) return FeatureOffView(setting: widget.setting);
    if (_error != null) return ErrorView(error: _error!, onRetry: _load);
    if (_data == null) return const LoadingView();
    return RefreshIndicator(onRefresh: _load, child: widget.builder(context, _data!, _load));
  }
}

/// A1 Dashboard.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final Map<String, Object?> _v = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final app = context.app;
    final a = app.admin;
    Future<void> one(String op, String key, Future<Object?> Function() f) async {
      if (!app.caps.has(op)) return;
      try {
        final r = await SiteApi.guard(f);
        if (mounted) setState(() => _v[key] = r);
      } catch (e) {
        if (mounted) setState(() => _v[key] = e);
      }
    }

    await Future.wait([
      one('health.status', 'health', a.health),
      one('editorial.inbox', 'inbox', () => a.inbox(role: 'approver')),
      one('notifications.unreadCount', 'unread', a.unreadCount),
      one('analytics.publishing', 'publishing', a.publishing),
      one('analytics.popular', 'popular', a.popular),
      one('cache.status', 'cache', a.cacheStatus),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    final caps = app.caps;
    final tiles = <Widget>[];
    String? healthText(Object? h) {
      if (h is! Map) return null;
      final s = '${h['status'] ?? h['state'] ?? ''}'.toLowerCase();
      return s == 'ok' || s == 'pass' || s == 'healthy' || s == 'ready' ? l.healthOk : l.healthProblem;
    }

    if (caps.has('health.status')) {
      tiles.add(_Tile(icon: Icons.monitor_heart_outlined, title: l.dashboardHealth, value: healthText(_v['health']), onTap: () => context.go('/admin/system')));
    }
    if (caps.has('editorial.inbox')) {
      final ib = _v['inbox'];
      tiles.add(_Tile(
        icon: Icons.fact_check_outlined,
        title: l.dashboardWaiting,
        value: ib is Map ? '${ib['waitingForMe'] ?? itemsOf(ib.cast<String, dynamic>()).length}' : null,
        onTap: () => context.go('/admin/approvals'),
      ));
    }
    if (caps.has('notifications.unreadCount')) {
      tiles.add(_Tile(icon: Icons.notifications_none, title: l.dashboardUnread, value: _v['unread'] is int ? '${_v['unread']}' : null, onTap: () => context.go('/admin/notifications')));
    }
    if (caps.has('analytics.publishing')) {
      final p = _v['publishing'];
      tiles.add(_Tile(
        icon: Icons.publish,
        title: l.dashboardPublished,
        value: p is Map ? '${p['total'] ?? p['count'] ?? itemsOf(p.cast<String, dynamic>()).length}' : null,
      ));
    }
    if (caps.has('cache.status')) {
      tiles.add(_Tile(icon: Icons.cached, title: l.dashboardCache, value: _v['cache'] is Map ? '✓' : null, onTap: () => context.go('/admin/cache')));
    }
    final popular = _v['popular'];
    if (tiles.isEmpty) {
      return const FeatureOffView(setting: 'EnabledSetList[]=health, editorial, notifications, cache, analytics');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(Tokens.space16), children: [
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 520 ? 2 : 1);
          final w = (c.maxWidth - (cols - 1) * Tokens.space16) / cols;
          return Wrap(spacing: Tokens.space16, runSpacing: Tokens.space16, children: [
            for (final t in tiles) SizedBox(width: w, child: t),
          ]);
        }),
        if (popular is Map) ...[
          const SizedBox(height: Tokens.space24),
          Semantics(header: true, child: Text(l.dashboardPopular, style: Theme.of(context).textTheme.titleMedium)),
          for (final p in itemsOf(popular.cast<String, dynamic>()))
            ListTile(
              title: Text('${p['name'] ?? p['nodeId']}'),
              trailing: Text('${p['views'] ?? p['count'] ?? ''}'),
              onTap: p['nodeId'] == null ? null : () => context.push('/location/${p['nodeId']}'),
            ),
        ],
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, this.value, this.onTap});
  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Tokens.radiusLg),
        child: Padding(
          padding: const EdgeInsets.all(Tokens.space16),
          child: Row(children: [
            Icon(icon, color: t.colorScheme.primary, size: 32),
            const SizedBox(width: Tokens.space16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.textTheme.labelLarge),
                const SizedBox(height: Tokens.space4),
                value == null
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(value!, style: t.textTheme.headlineSmall),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A2 Approvals.
class ApprovalsScreen extends StatelessWidget {
  const ApprovalsScreen({super.key});

  Future<void> _decide(BuildContext context, Map<String, dynamic> item, bool approve, Future<void> Function() reload) async {
    final l = context.l10n;
    final app = context.app;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(approve ? l.approvalsApprove : l.approvalsReject),
        content: TextField(controller: ctrl, decoration: InputDecoration(labelText: l.approvalsCommentHint), maxLines: 3),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.actionCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(approve ? l.approvalsApprove : l.approvalsReject)),
        ],
      ),
    );
    final comment = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true) return;
    final id = (item['id'] as num).toInt();
    try {
      await SiteApi.guard(() => approve
          ? app.admin.approve(id, comment: comment.isEmpty ? null : comment)
          : app.admin.reject(id, comment: comment.isEmpty ? null : comment));
      if (context.mounted) showSnack(context, l.approvalsDone);
      await reload();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _SetLoader(
      op: 'editorial.inbox',
      setting: 'EnabledSetList[]=editorial',
      load: (app) => app.admin.inbox(),
      builder: (context, data, reload) {
        final items = itemsOf(data);
        items.sort((a, b) => (b['waitingForMe'] == true ? 1 : 0) - (a['waitingForMe'] == true ? 1 : 0));
        if (items.isEmpty) return ListView(children: [const SizedBox(height: 80), EmptyView(text: l.emptyApprovals, icon: Icons.fact_check_outlined)]);
        return ListView(children: [
          for (final it in items)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: Tokens.space16, vertical: Tokens.space8),
              child: Padding(
                padding: const EdgeInsets.all(Tokens.space12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${it['name'] ?? it['title'] ?? '#${it['objectId']}'}', style: Theme.of(context).textTheme.titleMedium),
                  Text([
                    if (it['version'] != null) l.versionsNumber((it['version'] as num).toInt()),
                    '${it['state'] ?? it['status'] ?? ''}',
                    formatDate(context, DateTime.tryParse('${it['created'] ?? it['modified'] ?? ''}')),
                  ].where((s) => s.isNotEmpty).join(' · ')),
                  const SizedBox(height: Tokens.space8),
                  Wrap(spacing: Tokens.space8, children: [
                    if (it['objectId'] != null && it['version'] != null)
                      TextButton(
                        onPressed: () => context.push('/edit/${it['objectId']}/versions'),
                        child: Text(l.actionVersions),
                      ),
                    if (it['isApprover'] == true || it['waitingForMe'] == true) ...[
                      OutlinedButton(onPressed: () => _decide(context, it, false, reload), child: Text(l.approvalsReject)),
                      FilledButton(onPressed: () => _decide(context, it, true, reload), child: Text(l.approvalsApprove)),
                    ],
                  ]),
                ]),
              ),
            ),
        ]);
      },
    );
  }
}

/// A3 Notifications.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _unread = false;
  int _gen = 0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    return Column(children: [
      if (app.caps.has('notifications.list'))
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.space16, vertical: Tokens.space8),
          child: Row(children: [
            FilterChip(
              label: Text(l.notificationsUnreadOnly),
              selected: _unread,
              onSelected: (v) => setState(() {
                _unread = v;
                _gen++;
              }),
            ),
            const Spacer(),
            TextButton(
              onPressed: () async {
                try {
                  await SiteApi.guard(app.admin.markAllRead);
                  setState(() => _gen++);
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              },
              child: Text(l.notificationsMarkAllRead),
            ),
          ]),
        ),
      Expanded(
        child: _SetLoader(
          key: ValueKey(_gen),
          op: 'notifications.list',
          setting: 'EnabledSetList[]=notifications',
          load: (app) => app.admin.notifications(state: _unread ? 'unread' : null),
          builder: (context, data, reload) {
            final items = itemsOf(data);
            if (items.isEmpty) return ListView(children: [const SizedBox(height: 80), EmptyView(text: l.emptyNotifications, icon: Icons.notifications_none)]);
            return ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final n = items[i];
                final unread = n['read'] == false || n['state'] == 'unread';
                return ListTile(
                  leading: Icon(unread ? Icons.circle : Icons.circle_outlined, size: 12, semanticLabel: unread ? l.dashboardUnread : null),
                  title: Text('${n['title'] ?? n['subject'] ?? n['type'] ?? ''}',
                      style: unread ? const TextStyle(fontWeight: FontWeight.w600) : null),
                  subtitle: Text([
                    '${n['message'] ?? n['body'] ?? ''}',
                    formatDate(context, DateTime.tryParse('${n['created'] ?? n['time'] ?? ''}')),
                  ].where((s) => s.isNotEmpty).join('\n')),
                  isThreeLine: true,
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      try {
                        if (v == 'read') await SiteApi.guard(() => app.admin.markRead(n['id'] as Object));
                        if (v == 'dismiss') await SiteApi.guard(() => app.admin.dismiss(n['id'] as Object));
                        await reload();
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                    itemBuilder: (_) => [
                      if (unread) PopupMenuItem(value: 'read', child: Text(l.notificationsMarkRead)),
                      PopupMenuItem(value: 'dismiss', child: Text(l.notificationsDismiss)),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    ]);
  }
}

/// A4 Users (read-only, spec G8).
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});
  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  final _q = TextEditingController();
  Timer? _t;
  int _gen = 0;

  @override
  void dispose() {
    _t?.cancel();
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(Tokens.space16),
        child: TextField(
          controller: _q,
          decoration: InputDecoration(hintText: l.usersSearchHint, prefixIcon: const Icon(Icons.search)),
          onChanged: (_) {
            _t?.cancel();
            _t = Timer(const Duration(milliseconds: 350), () => setState(() => _gen++));
          },
        ),
      ),
      Expanded(
        child: _SetLoader(
          key: ValueKey(_gen),
          op: 'users.list',
          setting: 'EnabledSetList[]=users',
          load: (app) => app.admin.users(q: _q.text.trim().isEmpty ? null : _q.text.trim()),
          builder: (context, data, reload) {
            final items = itemsOf(data);
            return ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final u = items[i];
                return ListTile(
                  leading: CircleAvatar(child: Text(('${u['name'] ?? u['login'] ?? '?'}').characters.first.toUpperCase())),
                  title: Text('${u['name'] ?? u['login']}'),
                  subtitle: Text([
                    if (u['login'] != null) '${u['login']}',
                    if (u['enabled'] == false) l.usersDisabled,
                  ].join(' · ')),
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    builder: (c) => _UserCard(id: (u['id'] as num).toInt()),
                  ),
                );
              },
            );
          },
        ),
      ),
    ]);
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({required this.id});
  final int id;
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return SizedBox(
      height: 360,
      child: _SetLoader(
        op: 'users.get',
        setting: 'EnabledSetList[]=users',
        load: (app) => app.admin.user(id),
        builder: (context, u, _) => ListView(padding: const EdgeInsets.all(Tokens.space16), children: [
          Text('${u['name'] ?? u['login']}', style: Theme.of(context).textTheme.titleLarge),
          if (u['login'] != null) Text('${u['login']}'),
          if (u['email'] != null) SelectableText('${u['email']}'),
          Text(u['enabled'] == false ? l.usersDisabled : l.usersEnabled),
          if (u['lastLogin'] != null) Text(formatDate(context, DateTime.tryParse('${u['lastLogin']}'))),
          const SizedBox(height: Tokens.space12),
          if (u['groups'] is List) ...[
            Text(l.usersGroups, style: Theme.of(context).textTheme.titleSmall),
            Wrap(spacing: Tokens.space8, children: [
              for (final g in (u['groups'] as List)) Chip(label: Text(g is Map ? '${g['name']}' : '$g')),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// A5 Cache.
class CacheScreen extends StatelessWidget {
  const CacheScreen({super.key});

  Future<void> _purge(BuildContext context, String what, Map<String, dynamic> body, Future<void> Function() reload) async {
    final l = context.l10n;
    if (!await confirm(context, l.cachePurgeConfirm(what))) return;
    if (!context.mounted) return;
    try {
      await SiteApi.guard(() => context.app.admin.cachePurge(body));
      if (context.mounted) showSnack(context, l.cachePurged);
      await reload();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _SetLoader(
      op: 'cache.status',
      setting: 'EnabledSetList[]=cache',
      load: (app) => app.admin.cacheStatus(),
      builder: (context, data, reload) => ListView(padding: const EdgeInsets.all(Tokens.space16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Tokens.space16),
            child: SelectableText(const JsonEncoder.withIndent('  ').convert(data), style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
          ),
        ),
        const SizedBox(height: Tokens.space16),
        if (context.app.caps.has('cache.purge')) ...[
          FilledButton.tonalIcon(
            onPressed: () => _purge(context, l.cachePurgeAll, {'all': true}, reload),
            icon: const Icon(Icons.delete_sweep_outlined),
            label: Text(l.cachePurgeAll),
          ),
          const SizedBox(height: Tokens.space8),
          OutlinedButton.icon(
            onPressed: () async {
              final p = await pickLocation(context);
              if (p != null && context.mounted) {
                await _purge(context, '${l.cachePurgeSubtree}: ${p.name}', {'subtree': p.locationId}, reload);
              }
            },
            icon: const Icon(Icons.account_tree_outlined),
            label: Text(l.cachePurgeSubtree),
          ),
          const SizedBox(height: Tokens.space8),
          OutlinedButton.icon(
            onPressed: () async {
              final c = TextEditingController();
              final tags = await showDialog<String>(
                context: context,
                builder: (d) => AlertDialog(
                  title: Text(l.cachePurgeTags),
                  content: TextField(controller: c, decoration: InputDecoration(hintText: l.cachePurgeTagsHint)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d), child: Text(l.actionCancel)),
                    FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(l.actionOk)),
                  ],
                ),
              );
              c.dispose();
              final list = (tags ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
              if (list.isNotEmpty && context.mounted) await _purge(context, list.join(', '), {'tags': list}, reload);
            },
            icon: const Icon(Icons.sell_outlined),
            label: Text(l.cachePurgeTags),
          ),
        ],
      ]),
    );
  }
}

/// A6 System.
class SystemScreen extends StatefulWidget {
  const SystemScreen({super.key});
  @override
  State<SystemScreen> createState() => _SystemScreenState();
}

class _SystemScreenState extends State<SystemScreen> {
  Map<String, dynamic>? _version;
  Map<String, dynamic>? _health;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final app = context.app;
    try {
      final v = await SiteApi.guard(() => app.api.version());
      Map<String, dynamic>? h;
      if (app.caps.has('health.status')) {
        try {
          h = await SiteApi.guard(app.admin.health);
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _version = v.value;
          _health = h;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  String _summary(AppState app) {
    final v = _version ?? const {};
    final s = app.caps.session;
    final sets = app.caps.operations.map((o) => o.split('.').first).toSet().toList()..sort();
    return [
      'site: ${app.site?.baseUrl}',
      'kernel: ${v['kernel']}',
      'api: ${v['api']}',
      'schema: ${v['schemaHash']}',
      'siteaccess: ${s?.siteaccess ?? v['siteaccess']}',
      'languages: ${s?.languages.join(', ')}',
      'sets: ${sets.join(', ')}',
      'health: ${_health?['status'] ?? '-'}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    if (_error != null) return ErrorView(error: _error!, onRetry: _load);
    if (_version == null) return const LoadingView();
    final v = _version!;
    final s = app.caps.session;
    final sets = app.caps.operations.map((o) => o.split('.').first).toSet().toList()..sort();
    final checks = (_health?['checks'] is List)
        ? (_health!['checks'] as List).whereType<Map>().toList()
        : (_health?['checks'] is Map)
            ? (_health!['checks'] as Map).entries.map((e) => {'name': e.key, ...(e.value is Map ? e.value as Map : {'status': e.value})}).toList()
            : const <Map>[];
    Widget row(String k, String? val) => ListTile(dense: true, title: Text(k), trailing: SelectableText(val ?? '–'));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.symmetric(vertical: Tokens.space8), children: [
        row(l.systemVersion, '${v['kernel']}'),
        row(l.systemApi, '${v['api']}'),
        row(l.systemSchema, '${v['schemaHash']}'),
        row(l.systemSiteaccess, s?.siteaccess ?? '${v['siteaccess']}'),
        row(l.systemLanguages, s?.languages.join(', ')),
        ListTile(
          title: Text(l.systemFeatureSets),
          subtitle: Text(sets.isEmpty ? l.systemNone : sets.join(', ')),
        ),
        if (checks.isNotEmpty) ...[
          const Divider(),
          ListTile(title: Text(l.systemChecks, style: Theme.of(context).textTheme.titleSmall)),
          for (final c in checks)
            ListTile(
              dense: true,
              leading: Icon(
                '${c['status']}'.toLowerCase() == 'ok' || '${c['status']}'.toLowerCase() == 'pass' ? Icons.check_circle_outline : Icons.warning_amber,
                color: '${c['status']}'.toLowerCase() == 'ok' || '${c['status']}'.toLowerCase() == 'pass'
                    ? Theme.of(context).extension<ExpColors>()?.success
                    : Theme.of(context).extension<ExpColors>()?.warning,
              ),
              title: Text('${c['name'] ?? c['id'] ?? ''}'),
              subtitle: c['message'] == null ? null : Text('${c['message']}'),
              trailing: Text('${c['status']}'),
            ),
        ],
        const SizedBox(height: Tokens.space16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.space16),
          child: OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _summary(app)));
              if (context.mounted) showSnack(context, l.systemCopied);
            },
            icon: const Icon(Icons.copy),
            label: Text(l.systemCopy),
          ),
        ),
      ]),
    );
  }
}
