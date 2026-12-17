// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/errors.dart';
import '../../core/api/models.dart';
import '../../core/api/site_api.dart';
import '../../core/sites/local_data.dart';
import '../../design/theme.dart';
import '../../widgets/common.dart';
import 'field_editors.dart';
import 'pickers.dart';

/// E1 My drafts: local drafts and pending saves (spec G3: no server-wide list of the user's drafts).
class DraftsScreen extends StatefulWidget {
  const DraftsScreen({super.key});
  @override
  State<DraftsScreen> createState() => _DraftsScreenState();
}

/// Local drafts merged with the user's drafts on the site (editorialMyDrafts, spec G3 resolved in 6.0.15).
class _DraftsScreenState extends State<DraftsScreen> {
  List<DraftRef> _server = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final app = context.app;
      try {
        final rows = await SiteApi.guard(app.editor.myDrafts);
        if (!mounted) return;
        setState(() => _server = [
              for (final r in rows)
                if (r['objectId'] != null && r['version'] != null)
                  DraftRef(
                    key: '${r['objectId']}:${r['version']}',
                    siteId: app.site!.id,
                    classIdentifier: '${r['classIdentifier'] ?? ''}',
                    name: '${r['name'] ?? ''}',
                    modified: DateTime.tryParse('${r['modified'] ?? ''}') ?? DateTime.now(),
                    contentId: (r['objectId'] as num).toInt(),
                    version: (r['version'] as num).toInt(),
                    language: r['language'] as String?,
                  ),
            ]);
      } catch (_) {
        // offline or an older site: the local list stays
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final local = context.app.drafts;
    final keys = local.map((d) => d.key).toSet();
    final all = [...local, ..._server.where((d) => !keys.contains(d.key))]..sort((a, b) => b.modified.compareTo(a.modified));
    return _DraftList(drafts: all, onRemoved: (key) => setState(() => _server = _server.where((d) => d.key != key).toList()));
  }
}

class _DraftList extends StatelessWidget {
  const _DraftList({required this.drafts, required this.onRemoved});
  final List<DraftRef> drafts;
  final void Function(String key) onRemoved;

  Future<void> _sendPending(BuildContext context, DraftRef d) async {
    final local = context.app.drafts.any((x) => x.key == d.key);
    if (local || d.contentId == null) {
      context.push('/edit/draft/${Uri.encodeComponent(d.key)}');
    } else {
      context.push('/edit/${d.contentId}/${d.version ?? 0}${d.language != null ? '?language=${d.language}' : ''}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final l = context.l10n;
    if (drafts.isEmpty) {
      return EmptyView(
        text: l.emptyDrafts,
        icon: Icons.edit_note,
        action: FilledButton.icon(onPressed: () => context.push('/edit/new'), icon: const Icon(Icons.add), label: Text(l.navCreate)),
      );
    }
    return ListView.separated(
      itemCount: drafts.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final d = drafts[i];
        final badges = [
          if (d.pendingSave) l.editorPendingSave,
          if (d.localOnly) l.editorLocalOnly,
          if (d.version != null) l.versionsNumber(d.version!),
          if (d.language != null) d.language!,
        ];
        return Dismissible(
          key: ValueKey(d.key),
          direction: DismissDirection.endToStart,
          confirmDismiss: (_) => confirm(context, l.editorDiscardConfirm, ok: l.editorDiscard),
          background: Container(
            color: Theme.of(context).colorScheme.error,
            alignment: AlignmentDirectional.centerEnd,
            padding: const EdgeInsets.symmetric(horizontal: Tokens.space24),
            child: Icon(Icons.delete, color: Theme.of(context).colorScheme.onError),
          ),
          onDismissed: (_) async {
            if (d.contentId != null && d.version != null) {
              try {
                await SiteApi.guard(() => app.editor.discard(d.contentId!, d.version!));
              } catch (_) {}
            }
            onRemoved(d.key);
            await app.removeDraftRef(d.key);
          },
          child: ListTile(
            leading: Icon(d.pendingSave ? Icons.cloud_off : Icons.edit_note),
            title: Text(d.name.isEmpty ? d.classIdentifier : d.name),
            subtitle: Text([d.classIdentifier, formatDate(context, d.modified), ...badges].join(' · ')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _sendPending(context, d),
          ),
        );
      },
    );
  }
}

/// E2 Create: parent, then class, then the form.
class CreateScreen extends StatefulWidget {
  const CreateScreen({super.key, this.parentId, this.classIdentifier});
  final int? parentId;
  final String? classIdentifier;
  @override
  State<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends State<CreateScreen> {
  Item? _parent;
  List<ClassInfo>? _classes;
  List<String>? _allowed;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.parentId != null) {
        try {
          final p = await SiteApi.guard(() => context.app.api.location(widget.parentId!));
          await _setParent(p.value);
        } catch (e) {
          setState(() => _error = e);
        }
      }
    });
  }

  Future<void> _setParent(Item p) async {
    final app = context.app;
    setState(() {
      _parent = p;
      _classes = null;
      _allowed = null;
      _error = null;
    });
    try {
      final all = await SiteApi.guard(app.api.classes);
      List<String>? allowed;
      if (app.caps.has('access.capabilities')) {
        try {
          final j = await app.api.getSet('/access/capabilities', query: {'nodeIds': p.locationId});
          final node = (j['nodes'] as List?)?.whereType<Map>().firstOrNull;
          allowed = (node?['createClasses'] as List?)?.whereType<String>().toList();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _classes = all;
        _allowed = allowed;
      });
      if (widget.classIdentifier != null) _pick(widget.classIdentifier!);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _pick(String identifier) {
    final p = _parent!;
    final lang = context.app.caps.session?.languages.firstOrNull;
    context.pushReplacement(
        '/edit/new/form?parent=${p.locationId}&class=${Uri.encodeQueryComponent(identifier)}${lang != null ? '&language=$lang' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    if (_error != null) return ErrorView(error: _error!, onRetry: () async => _parent != null ? _setParent(_parent!) : null);
    if (_parent == null) {
      return EmptyView(
        text: l.editorPickParent,
        icon: Icons.account_tree_outlined,
        action: FilledButton.icon(
          onPressed: () async {
            final p = await pickLocation(context);
            if (p != null) await _setParent(p);
          },
          icon: const Icon(Icons.folder_open),
          label: Text(l.editorPickHere),
        ),
      );
    }
    final classes = _classes;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(
        leading: const Icon(Icons.folder_outlined),
        title: Text(_parent!.name),
        subtitle: Text(l.editorPickParent),
        trailing: TextButton(
          onPressed: () async {
            final p = await pickLocation(context, startAt: _parent!.locationId);
            if (p != null) await _setParent(p);
          },
          child: Text(l.locationsMove),
        ),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.all(Tokens.space16),
        child: Semantics(header: true, child: Text(l.editorPickClass, style: Theme.of(context).textTheme.titleMedium)),
      ),
      Expanded(
        child: classes == null
            ? const LoadingView()
            : ListView(children: [
                for (final c in classes.where((c) => _allowed == null || _allowed!.contains(c.identifier)))
                  ListTile(
                    leading: Icon(c.container ? Icons.folder_outlined : Icons.description_outlined),
                    title: Text(c.name),
                    subtitle: c.description == null || c.description!.isEmpty ? null : Text(c.description!, maxLines: 2),
                    onTap: () => _pick(c.identifier),
                  ),
              ]),
      ),
    ]);
  }
}

class _Upload {
  _Upload(this.name, this.bytes, this.mime) : alt = '';
  final String name;
  final Uint8List bytes;
  final String? mime;
  String alt;
  bool decorative = false;
  double progress = 0;
  String? state; // null, 'ok', 'failed'
  Object? error;
}

/// E4 Media: upload images into a folder (uploadImage, multipart).
class MediaScreen extends StatefulWidget {
  const MediaScreen({super.key});
  @override
  State<MediaScreen> createState() => _MediaScreenState();
}

class _MediaScreenState extends State<MediaScreen> {
  Item? _folder;
  final List<_Upload> _files = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final app = context.app;
      final id = app.local.getInt('media.folder.${app.site!.id}') ?? app.config.defaultMediaParent;
      if (id != null) {
        try {
          final f = await SiteApi.guard(() => app.api.location(id));
          if (mounted) setState(() => _folder = f.value);
        } catch (_) {}
      }
    });
  }

  Future<void> _add() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    final picked = <_Upload>[];
    for (final f in files) {
      picked.add(_Upload(f.name, await f.readAsBytes(), mimeFromName(f.name)));
    }
    if (picked.isNotEmpty) setState(() => _files.addAll(picked));
  }

  Future<void> _upload() async {
    final app = context.app;
    final l = context.l10n;
    if (_folder == null) return;
    for (final u in _files.where((u) => u.state != 'ok')) {
      if (app.config.requireAltText && !u.decorative && u.alt.trim().isEmpty) {
        showSnack(context, l.editorAltRequired);
        return;
      }
    }
    setState(() => _busy = true);
    for (final u in _files.where((u) => u.state != 'ok')) {
      try {
        await SiteApi.guard(() => app.editor.uploadImage(
              bytes: u.bytes,
              filename: u.name,
              mimeType: u.mime,
              parentId: _folder!.locationId!,
              name: u.name.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), ''),
              alt: u.decorative ? '' : u.alt.trim(),
              onProgress: (p) => setState(() => u.progress = p),
            ));
        setState(() => u.state = 'ok');
      } catch (e) {
        setState(() {
          u.state = 'failed';
          u.error = e;
        });
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(
        leading: const Icon(Icons.folder_outlined),
        title: Text(_folder?.name ?? l.mediaChooseFolder),
        subtitle: Text(l.mediaFolder),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          final p = await pickLocation(context, startAt: _folder?.locationId);
          if (p == null) return;
          await app.local.setInt('media.folder.${app.site!.id}', p.locationId!);
          setState(() => _folder = p);
        },
      ),
      const Divider(height: 1),
      Expanded(
        child: _files.isEmpty
            ? EmptyView(
                text: l.mediaTitle,
                icon: Icons.add_photo_alternate_outlined,
                action: FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: Text(l.editorPickImage)),
              )
            : ListView(padding: const EdgeInsets.all(Tokens.space16), children: [
                for (final u in _files)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Tokens.space12),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(Tokens.radiusSm),
                          child: Image.memory(u.bytes, width: 88, height: 88, fit: BoxFit.cover, semanticLabel: u.alt),
                        ),
                        const SizedBox(width: Tokens.space12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Text(u.name, style: Theme.of(context).textTheme.titleSmall),
                            TextFormField(
                              initialValue: u.alt,
                              enabled: !u.decorative && u.state != 'ok',
                              decoration: InputDecoration(labelText: l.editorAltText, isDense: true),
                              onChanged: (v) => u.alt = v,
                            ),
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: u.decorative,
                              title: Text(l.editorDecorative),
                              onChanged: u.state == 'ok' ? null : (v) => setState(() => u.decorative = v ?? false),
                            ),
                            if (u.state == null && _busy) LinearProgressIndicator(value: u.progress),
                            if (u.state == 'ok')
                              Row(children: [
                                Icon(Icons.check_circle, color: Theme.of(context).extension<ExpColors>()?.success),
                                const SizedBox(width: Tokens.space8),
                                Text(l.mediaUploaded),
                              ]),
                            if (u.state == 'failed')
                              Text('${l.mediaFailed}: ${errorText(context, u.error ?? '')}',
                                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ]),
                        ),
                        if (u.state != 'ok')
                          IconButton(
                            tooltip: l.actionRemove,
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _files.remove(u)),
                          ),
                      ]),
                    ),
                  ),
                const SizedBox(height: Tokens.space8),
                OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: Text(l.editorPickImage)),
              ]),
      ),
      if (_files.any((u) => u.state != 'ok'))
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(Tokens.space12),
            child: FilledButton.icon(
              onPressed: _busy || _folder == null ? null : _upload,
              icon: const Icon(Icons.cloud_upload_outlined),
              label: Text(l.mediaUpload),
            ),
          ),
        ),
    ]);
  }
}

/// E5 Locations of an object.
class LocationsScreen extends StatefulWidget {
  const LocationsScreen({super.key, required this.contentId});
  final int contentId;
  @override
  State<LocationsScreen> createState() => _LocationsScreenState();
}

class _LocationsScreenState extends State<LocationsScreen> {
  Map<String, dynamic>? _c;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final c = await SiteApi.guard(() => context.app.editor.contentVersion(widget.contentId));
      if (mounted) setState(() => _c = c);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _run(Future<MutationResult> Function() f) async {
    try {
      await SiteApi.guard(f);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    return Scaffold(
      appBar: AppBar(title: Text(_c?['name'] as String? ?? l.actionLocations)),
      floatingActionButton: _c == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () async {
                final p = await pickLocation(context);
                if (p != null) await _run(() => app.editor.addLocation(widget.contentId, p.locationId!));
              },
              icon: const Icon(Icons.add_location_alt_outlined),
              label: Text(l.locationsAdd),
            ),
      body: _error != null
          ? ErrorView(error: _error!, onRetry: _load)
          : _c == null
              ? const LoadingView()
              : ListView(children: [
                  for (final loc in (_c!['locations'] as List? ?? const []).whereType<Map>())
                    ListTile(
                      leading: Icon(loc['hidden'] == true ? Icons.visibility_off_outlined : Icons.place_outlined),
                      title: Text('/${loc['urlAlias'] ?? ''}'),
                      subtitle: Text([
                        loc['pathString'],
                        if ((_c!['mainLocation'] as Map?)?['id'] == loc['id']) l.locationsMain,
                        if (loc['hidden'] == true) l.contentHidden,
                      ].join(' · ')),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) async {
                          final id = (loc['id'] as num).toInt();
                          switch (v) {
                            case 'move':
                              final p = await pickLocation(context);
                              if (p != null) await _run(() => app.editor.move(id, p.locationId!));
                            case 'hide':
                              await _run(() => app.editor.setHidden(id, true));
                            case 'reveal':
                              await _run(() => app.editor.setHidden(id, false));
                            case 'trash':
                              if (context.mounted && await confirm(context, l.locationsTrashConfirm, ok: l.locationsTrash)) {
                                await _run(() => app.editor.trashLocation(id));
                              }
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'move', child: Text(l.locationsMove)),
                          PopupMenuItem(
                            value: loc['hidden'] == true ? 'reveal' : 'hide',
                            child: Text(loc['hidden'] == true ? l.locationsReveal : l.locationsHide),
                          ),
                          PopupMenuItem(value: 'trash', child: Text(l.locationsTrash)),
                        ],
                      ),
                    ),
                ]),
    );
  }
}

/// E6 Translations.
class TranslationsScreen extends StatefulWidget {
  const TranslationsScreen({super.key, required this.contentId});
  final int contentId;
  @override
  State<TranslationsScreen> createState() => _TranslationsScreenState();
}

class _TranslationsScreenState extends State<TranslationsScreen> {
  Item? _item;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final f = await SiteApi.guard(() => context.app.api.content(widget.contentId));
        if (mounted) setState(() => _item = f.value);
      } catch (e) {
        if (mounted) setState(() => _error = e);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    final all = app.caps.session?.translations ?? const [];
    final item = _item;
    return Scaffold(
      appBar: AppBar(title: Text(item?.name ?? l.actionTranslations)),
      body: _error != null
          ? ErrorView(error: _error!)
          : item == null
              ? const LoadingView()
              : ListView(children: [
                  for (final code in item.languages)
                    ListTile(
                      leading: const Icon(Icons.translate),
                      title: Text(all.where((t) => t.code == code).firstOrNull?.name ?? code),
                      subtitle: Text(code + (code == item.mainLanguage ? ' · ${l.locationsMain}' : '')),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => context.push('/edit/${item.id}/0?language=$code'),
                    ),
                  const Divider(),
                  ListTile(title: Text(l.translationsInto, style: Theme.of(context).textTheme.titleSmall)),
                  for (final t in all.where((t) => !item.languages.contains(t.code)))
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: Text(t.name),
                      subtitle: Text(t.code),
                      onTap: () async {
                        try {
                          final r = await SiteApi.guard(() => app.editor.translate(item.id, t.code, const []));
                          if (context.mounted) context.push('/edit/${item.id}/${r.version ?? 0}?language=${t.code}');
                        } catch (e) {
                          if (context.mounted) showError(context, e);
                        }
                      },
                    ),
                ]),
    );
  }
}

/// E7 Versions and diff (set editorial).
class VersionsScreen extends StatefulWidget {
  const VersionsScreen({super.key, required this.contentId});
  final int contentId;
  @override
  State<VersionsScreen> createState() => _VersionsScreenState();
}

class _VersionsScreenState extends State<VersionsScreen> {
  List<Map<String, dynamic>>? _versions;
  Object? _error;
  final Set<int> _sel = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final v = await SiteApi.guard(() => context.app.editor.versions(widget.contentId));
      if (mounted) setState(() => _versions = v);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  String _status(BuildContext context, String? s) {
    final l = context.l10n;
    switch (s) {
      case 'draft':
      case 'internal_draft':
        return l.statusDraft;
      case 'published':
        return l.statusPublished;
      case 'pending':
        return l.statusPending;
      case 'archived':
        return l.statusArchived;
      case 'rejected':
        return l.statusRejected;
    }
    return s ?? '';
  }

  Future<void> _compare() async {
    final s = _sel.toList()..sort();
    try {
      final d = await SiteApi.guard(() => context.app.editor.diff(widget.contentId, s[0], s[1]));
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (c) => _DiffScreen(diff: d, from: s[0], to: s[1])));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    if (!app.caps.has('editorial.versions')) {
      return Scaffold(appBar: AppBar(title: Text(l.versionsTitle)), body: const FeatureOffView(setting: 'EnabledSetList[]=editorial'));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l.versionsTitle),
        actions: [
          TextButton(onPressed: _sel.length == 2 ? _compare : null, child: Text(l.versionsCompare)),
        ],
      ),
      body: _error != null
          ? ErrorView(error: _error!, onRetry: _load)
          : _versions == null
              ? const LoadingView()
              : Column(children: [
                  Padding(padding: const EdgeInsets.all(Tokens.space12), child: Text(l.versionsSelectTwo)),
                  Expanded(
                    child: ListView(children: [
                      for (final v in _versions!)
                        Builder(builder: (context) {
                          final n = (v['version'] as num).toInt();
                          final st = v['status'] as String?;
                          return CheckboxListTile(
                            value: _sel.contains(n),
                            onChanged: (on) => setState(() {
                              if (on == true) {
                                if (_sel.length == 2) _sel.remove(_sel.first);
                                _sel.add(n);
                              } else {
                                _sel.remove(n);
                              }
                            }),
                            title: Text(l.versionsNumber(n)),
                            subtitle: Text([
                              _status(context, st),
                              formatDate(context, DateTime.tryParse('${v['modified'] ?? v['created'] ?? ''}')),
                              ...((v['languages'] as List?)?.whereType<String>() ?? const <String>[]),
                            ].join(' · ')),
                            secondary: PopupMenuButton<String>(
                              onSelected: (a) async {
                                try {
                                  if (a == 'open') {
                                    context.push('/edit/${widget.contentId}/$n');
                                  } else if (a == 'restore') {
                                    final r = await SiteApi.guard(() => app.editor.newDraft(widget.contentId, fromVersion: n));
                                    final nv = (r['version'] as num?)?.toInt();
                                    if (context.mounted && nv != null) context.push('/edit/${widget.contentId}/$nv');
                                  } else if (a == 'discard') {
                                    if (!await confirm(context, l.editorDiscardConfirm, ok: l.editorDiscard)) return;
                                    await SiteApi.guard(() => app.editor.discardVersion(widget.contentId, n));
                                    await _load();
                                  }
                                } on ApiError catch (e) {
                                  if (context.mounted) showError(context, e);
                                }
                              },
                              itemBuilder: (_) => [
                                if (st == 'draft' && v['mine'] == true) PopupMenuItem(value: 'open', child: Text(l.actionEdit)),
                                if (st == 'archived' || st == 'published') PopupMenuItem(value: 'restore', child: Text(l.versionsRestore)),
                                if (st == 'draft') PopupMenuItem(value: 'discard', child: Text(l.editorDiscard)),
                              ],
                            ),
                          );
                        }),
                    ]),
                  ),
                ]),
    );
  }
}

class _DiffScreen extends StatelessWidget {
  const _DiffScreen({required this.diff, required this.from, required this.to});
  final Map<String, dynamic> diff;
  final int from;
  final int to;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    final fields = (diff['fields'] as List? ?? const []).whereType<Map>().toList();
    return Scaffold(
      appBar: AppBar(title: Text('${l.versionsNumber(from)} → ${l.versionsNumber(to)}')),
      body: ListView(padding: const EdgeInsets.all(Tokens.space16), children: [
        for (final f in fields)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Tokens.space12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${f['identifier']}', style: t.textTheme.titleSmall),
                if (f['changed'] != true)
                  Text(l.versionsUnchanged, style: t.textTheme.bodySmall)
                else ...[
                  const SizedBox(height: Tokens.space8),
                  Container(
                    color: t.colorScheme.error.withValues(alpha: 0.10),
                    padding: const EdgeInsets.all(Tokens.space8),
                    child: Text('− ${f['from'] ?? ''}', style: t.textTheme.bodyMedium),
                  ),
                  const SizedBox(height: Tokens.space4),
                  Container(
                    color: (t.extension<ExpColors>()?.success ?? Colors.green).withValues(alpha: 0.12),
                    padding: const EdgeInsets.all(Tokens.space8),
                    child: Text('+ ${f['to'] ?? ''}', style: t.textTheme.bodyMedium),
                  ),
                ],
              ]),
            ),
          ),
      ]),
    );
  }
}
