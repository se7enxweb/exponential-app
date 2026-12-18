// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/errors.dart';
import '../../core/api/models.dart';
import '../../core/api/operations.dart';
import '../../core/api/site_api.dart';
import '../../core/sites/local_data.dart';
import '../../design/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/field_view.dart';
import 'field_codec.dart';
import 'field_editors.dart';

String newRemoteId() {
  final r = Random.secure();
  final hex = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  return 'app-${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// E3 Edit: the form of the class contract, save draft, preview, publish, discard (spec 4).
/// Leaves the editor after a discard: back where the user came from, or to My drafts when the editor was opened
/// directly (a link, a reload): `pop` alone found nothing to pop there and the user stayed in the editor.
void leaveEditorAfterDiscard(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/edit/drafts');
  }
}

class EditScreen extends StatefulWidget {
  const EditScreen({
    super.key,
    this.contentId,
    this.version = 0,
    this.parentId,
    this.classIdentifier,
    this.language,
    this.draftKey,
  });

  final int? contentId;

  /// 0: start from the published version.
  final int version;
  final int? parentId;
  final String? classIdentifier;
  final String? language;

  /// A local draft to continue (autosaved form).
  final String? draftKey;

  @override
  State<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<EditScreen> {
  final List<FieldState> _fields = [];
  bool _loading = true;
  Object? _loadError;
  bool _busy = false;
  bool _dirty = false;
  bool _draftEditingOff = false;
  int? _contentId;
  int? _version;
  int? _openedCurrentVersion;
  String? _classIdentifier;
  String? _className;
  String? _language;
  String? _lockedBy;
  late String _draftKey;
  Timer? _autosave;
  bool _lockHeld = false;

  @override
  void initState() {
    super.initState();
    _contentId = widget.contentId;
    _version = widget.version > 0 ? widget.version : null;
    _classIdentifier = widget.classIdentifier;
    _language = widget.language;
    _draftKey = widget.draftKey ??
        (widget.contentId != null ? '${widget.contentId}:${widget.version}' : 'new:${newRemoteId().substring(4)}');
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _autosave = Timer.periodic(const Duration(seconds: 5), (_) => _autosaveNow());
  }

  @override
  void dispose() {
    _autosave?.cancel();
    if (_lockHeld && _contentId != null) {
      unawaited(context.app.editor.lockRelease(_contentId!).catchError((_) => <String, dynamic>{}));
    }
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final app = context.app;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final local = app.drafts.where((d) => d.key == _draftKey).firstOrNull;
      Item? item;
      if (_contentId != null) {
        item = (await SiteApi.guard(() => app.api.content(_contentId!, lang: _language))).value;
        _classIdentifier ??= item.classIdentifier;
        _className = item.className;
        _language ??= item.language;
      }
      // the class contract (signed in); fall back to the form fields of GraphQL
      List<FieldDef> defs;
      try {
        final ci = await SiteApi.guard(() => app.api.classInfo(_classIdentifier!));
        _className = ci.name;
        defs = ci.fields;
      } catch (_) {
        defs = const [];
      }
      Map<String, Map<String, dynamic>> form = {};
      if (_contentId != null) {
        try {
          final c = await SiteApi.guard(() => app.editor.contentVersion(_contentId!, version: _version, language: _language));
          _openedCurrentVersion = (c?['currentVersion'] as num?)?.toInt();
          for (final f in (c?['formFields'] as List? ?? const []).whereType<Map>()) {
            form['${f['identifier']}'] = f.cast<String, dynamic>();
          }
        } catch (_) {}
      }
      if (defs.isEmpty) {
        defs = form.values
            .map((f) => FieldDef({
                  'identifier': f['identifier'],
                  'name': f['name'],
                  'datatype': f['datatype'],
                  'required': f['required'],
                }))
            .toList();
      }
      _fields.clear();
      for (final d in defs.where((d) => !hiddenDatatypes.contains(d.datatype))) {
        String? value;
        final restValue = item?.fields[d.identifier];
        if (_version != null && form[d.identifier]?['value'] != null && !isRichText(d.datatype)) {
          value = '${form[d.identifier]!['value']}';
        } else {
          value = encodeForEditor(d.datatype, restValue);
        }
        if (local != null && local.values.containsKey(d.identifier)) value = local.values[d.identifier];
        final img = ImageValue.tryParse(restValue);
        _fields.add(FieldState(
          d,
          value: value,
          currentImageUrl: img?.urlFor(app.config.thumbnailAlias),
          currentFileName: restValue is Map ? (restValue['fileName'] as String?) : null,
        )..dirty = local != null && local.values.containsKey(d.identifier));
      }
      _dirty = _fields.any((f) => f.dirty);
      if (local?.contentId != null) {
        _contentId ??= local!.contentId;
        _version ??= local!.version;
      }
      // edit lock (set editorial, spec E3)
      if (_contentId != null && app.caps.has('editorial.lock.acquire')) {
        try {
          await app.editor.lockAcquire(_contentId!);
          _lockHeld = true;
        } on ApiError catch (e) {
          if (e.kind == ApiErrorKind.conflict) _lockedBy = e.message ?? '…';
        }
      }
    } catch (e) {
      _loadError = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  String get _title {
    final name = _fields
        .where((f) => f.datatype == 'ezstring' && f.value != null)
        .map((f) => f.value!)
        .firstOrNull;
    return name ?? context.l10n.editorNewTitle(_className ?? _classIdentifier ?? '');
  }

  Future<void> _autosaveNow() async {
    if (!_dirty || !mounted) return;
    await context.app.saveDraftRef(_ref());
  }

  DraftRef _ref({bool pending = false}) => DraftRef(
        key: _draftKey,
        siteId: context.app.site!.id,
        classIdentifier: _classIdentifier ?? '',
        name: _title,
        modified: DateTime.now(),
        contentId: _contentId,
        version: _version,
        parentId: widget.parentId,
        language: _language,
        values: {for (final f in _fields.where((f) => f.dirty && !f.isFile)) f.def.identifier: f.text.text},
        pendingSave: pending,
      );

  bool _validate({required bool forCreate}) {
    final l = context.l10n;
    var ok = true;
    for (final f in _fields) {
      f.error = null;
      if (forCreate && f.def.required && !f.hasValue && coreDatatypes.contains(f.datatype)) {
        f.error = l.editorFieldRequired(f.def.name);
        ok = false;
      }
      if (f.datatype == 'ezimage' && f.bytes != null && context.app.config.requireAltText && !f.decorative &&
          (f.alt ?? '').trim().isEmpty) {
        f.error = l.editorAltRequired;
        ok = false;
      }
    }
    setState(() {});
    return ok;
  }

  List<List<FieldInput>> _chunks({required bool all}) {
    final text = <FieldInput>[];
    final files = <FieldInput>[];
    for (final f in _fields) {
      if (!all && !f.dirty) continue;
      if (f.isFile) {
        if (f.bytes != null) {
          final alt = f.datatype == 'ezimage' && !f.decorative && (f.alt ?? '').trim().isNotEmpty ? f.alt!.trim() : null;
          files.add(FieldInput(f.def.identifier, value: alt, bytes: f.bytes, filename: f.filename, mimeType: f.mimeType));
        }
        continue;
      }
      if (!coreDatatypes.contains(f.datatype) && !extendedDatatypes.contains(f.datatype)) continue;
      if (all && f.value == null) continue;
      text.add(FieldInput(f.def.identifier,
          value: valueForSend(f.datatype, f.text.text), format: formatFor(f.datatype)));
    }
    final out = <List<FieldInput>>[];
    out.add([...text, if (files.isNotEmpty) files.first]);
    for (final f in files.skip(1)) {
      out.add([f]);
    }
    return out;
  }

  /// Saves the form as a draft on the server; returns false when it could not (shown to the user).
  Future<bool> _save({bool quiet = false}) async {
    final app = context.app;
    final l = context.l10n;
    final creating = _contentId == null;
    if (!_validate(forCreate: creating)) return false;
    setState(() => _busy = true);
    try {
      final chunks = _chunks(all: creating);
      for (var i = 0; i < chunks.length; i++) {
        final fields = chunks[i];
        if (fields.isEmpty && !creating) continue;
        MutationResult r;
        if (_contentId == null) {
          r = await SiteApi.guard(() => app.editor.create(
                parentId: widget.parentId!,
                classIdentifier: _classIdentifier!,
                fields: fields,
                language: _language,
                remoteId: newRemoteId(),
              ));
        } else if (_version != null && !_draftEditingOff) {
          try {
            r = await SiteApi.guard(() => app.editor.updateDraft(_contentId!, _version!, fields, language: _language));
          } on ApiError catch (e) {
            if (e.kind != ApiErrorKind.disabled) rethrow;
            _draftEditingOff = true; // spec G4: without DraftEditing every save is a new version
            r = await SiteApi.guard(() => app.editor.update(_contentId!, fields, language: _language));
          }
        } else {
          r = await SiteApi.guard(() => app.editor.update(_contentId!, fields, language: _language));
        }
        _contentId = r.contentId ?? _contentId;
        _version = r.version ?? _version;
      }
      for (final f in _fields) {
        f.dirty = false;
      }
      _dirty = false;
      final old = _draftKey;
      _draftKey = '$_contentId:$_version';
      await app.removeDraftRef(old);
      await app.saveDraftRef(_ref());
      if (!quiet && mounted) showSnack(context, l.editorSaved);
      return true;
    } on ApiError catch (e) {
      if (e.kind == ApiErrorKind.network) {
        await app.saveDraftRef(_ref(pending: true));
        if (mounted) showSnack(context, l.editorSavedOffline);
      } else {
        if (e.field != null) {
          for (final f in _fields.where((f) => f.def.identifier == e.field)) {
            f.error = e.message;
          }
        }
        if (mounted) showError(context, e);
      }
      return false;
    } catch (e) {
      if (mounted) showError(context, e);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publish({bool force = false}) async {
    final app = context.app;
    final l = context.l10n;
    if (_dirty || _version == null) {
      if (!await _save(quiet: true)) return;
    }
    if (_contentId == null || _version == null) return;
    setState(() => _busy = true);
    try {
      final r = await SiteApi.guard(() => app.editor.publish(_contentId!, _version!,
          expectedVersion: force || _openedCurrentVersion == null || widget.contentId == null ? null : _openedCurrentVersion));
      await app.removeDraftRef(_draftKey);
      if (!mounted) return;
      switch (r.status) {
        case 'PUBLISHED':
          showSnack(context, l.editorPublished);
          context.pushReplacement(r.nodeId != null ? '/location/${r.nodeId}' : '/content/$_contentId');
        case 'PENDING':
          showSnack(context, l.editorPending);
          context.pop();
        case 'CANCELLED':
          showSnack(context, l.editorCancelled);
        default:
          showSnack(context, r.status);
      }
    } on ApiError catch (e) {
      if (e.kind == ApiErrorKind.conflict && mounted) {
        final choice = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(l.editorConflictTitle),
            content: Text(l.editorConflictBody),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, 'reload'), child: Text(l.editorConflictReload)),
              FilledButton(onPressed: () => Navigator.pop(c, 'force'), child: Text(l.editorConflictPublishAnyway)),
            ],
          ),
        );
        if (choice == 'force') return _publish(force: true);
        if (choice == 'reload') return _load();
      } else if (mounted) {
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _discard() async {
    final app = context.app;
    final l = context.l10n;
    if (!await confirm(context, l.editorDiscardConfirm, ok: l.editorDiscard)) return;
    var stays = false;
    try {
      if (_contentId != null && _version != null) {
        try {
          await SiteApi.guard(() => app.editor.discard(_contentId!, _version!));
        } on ApiError catch (e) {
          if (e.kind != ApiErrorKind.disabled) rethrow;
          if (app.caps.has('editorial.drafts.discard')) {
            await SiteApi.guard(() => app.editor.discardVersion(_contentId!, _version!));
          } else {
            // No way to discard on this site (no editorial operations, graphql.ini DraftEditing off): the draft
            // stays there; the editor is left all the same, with the reason.
            stays = true;
          }
        }
      }
    } catch (e) {
      if (mounted) showError(context, e);
      return;
    }
    await app.removeDraftRef(_draftKey);
    if (!mounted) return;
    // nothing to autosave on the way out (PopScope saves a dirty form when the editor is left)
    _dirty = false;
    if (stays) showSnack(context, l.editorDiscardUnavailable);
    leaveEditorAfterDiscard(context);
  }

  void _preview() {
    final values = <String, dynamic>{};
    for (final f in _fields) {
      if (f.isFile) {
        if (f.currentImageUrl != null) {
          values[f.def.identifier] = {'url': f.currentImageUrl, 'variations': const [], 'alt': null};
        }
        continue;
      }
      if (f.value == null) continue;
      values[f.def.identifier] = isRichText(f.datatype) ? {'html': liteToHtml(f.text.text)} : f.text.text;
    }
    final item = Item({'id': _contentId ?? 0, 'name': _title, 'className': _className, 'fields': values});
    Navigator.of(context).push(MaterialPageRoute(
      builder: (c) => Scaffold(
        appBar: AppBar(title: Text('${c.l10n.editorPreview}: ${item.name}')),
        body: SingleChildScrollView(
          child: ReadingColumn(
            child: Padding(
              padding: const EdgeInsets.all(Tokens.space16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.name, style: Theme.of(c).textTheme.headlineMedium),
                const SizedBox(height: Tokens.space24),
                FieldsView(item: item),
              ]),
            ),
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    final readOnly = _lockedBy != null;
    final editUrl = _contentId == null ? null : '${app.site!.baseUrl}/content/edit/$_contentId';
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => _save(),
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => _save(),
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () => _publish(),
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): () => _publish(),
      },
      child: PopScope(
        onPopInvokedWithResult: (_, __) => _autosaveNow(),
        child: Scaffold(
          appBar: AppBar(
            title: Text(_loading ? '' : _title, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(tooltip: l.editorPreview, icon: const Icon(Icons.visibility_outlined), onPressed: _loading ? null : _preview),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'discard') _discard();
                  if (v == 'versions' && _contentId != null) context.push('/edit/$_contentId/versions');
                },
                itemBuilder: (_) => [
                  if (_contentId != null && app.caps.has('editorial.versions'))
                    PopupMenuItem(value: 'versions', child: Text(l.actionVersions)),
                  PopupMenuItem(value: 'discard', child: Text(l.editorDiscard)),
                ],
              ),
            ],
          ),
          body: _loading
              ? const LoadingView()
              : _loadError != null
                  ? ErrorView(error: _loadError!, onRetry: _load)
                  : Column(children: [
                      if (_busy) const LinearProgressIndicator(),
                      if (readOnly)
                        MaterialBanner(
                          content: Text(l.editorLocked(_lockedBy!)),
                          leading: const Icon(Icons.lock_outline),
                          actions: [TextButton(onPressed: () => context.pop(), child: Text(l.actionClose))],
                        ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(Tokens.space16),
                          child: ReadingColumn(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              if (_language != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: Tokens.space16),
                                  child: Text('${l.editorLanguage}: $_language', style: Theme.of(context).textTheme.labelMedium),
                                ),
                              for (final f in _fields)
                                FieldEditor(
                                  key: ValueKey(f.def.identifier),
                                  state: f,
                                  readOnly: readOnly,
                                  editUrl: editUrl,
                                  onChanged: () => setState(() => _dirty = true),
                                ),
                            ]),
                          ),
                        ),
                      ),
                      if (!readOnly)
                        SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.all(Tokens.space12),
                            child: Row(children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _busy ? null : () => _save(),
                                  icon: const Icon(Icons.save_outlined),
                                  label: Text(l.editorSaveDraft),
                                ),
                              ),
                              const SizedBox(width: Tokens.space12),
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _busy ? null : () => _publish(),
                                  icon: const Icon(Icons.send),
                                  label: Text(l.editorPublish),
                                ),
                              ),
                            ]),
                          ),
                        ),
                    ]),
        ),
      ),
    );
  }
}
