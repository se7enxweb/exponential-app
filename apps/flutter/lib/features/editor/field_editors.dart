// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/models.dart';
import '../../design/theme.dart';
import '../../widgets/common.dart';
import 'field_codec.dart';
import 'pickers.dart';

/// The editing state of one field: a text value, or a picked file.
class FieldState {
  FieldState(this.def, {String? value, this.currentImageUrl, this.currentFileName}) : text = TextEditingController(text: value);

  final FieldDef def;
  final TextEditingController text;
  Uint8List? bytes;
  String? filename;
  String? mimeType;
  String? alt;
  bool decorative = false;
  String? currentImageUrl;
  String? currentFileName;
  String? error;
  bool dirty = false;

  String get datatype => def.datatype;
  String? get value => text.text.isEmpty ? null : text.text;
  bool get isFile => fileDatatypes.contains(datatype);
  bool get hasValue => isFile ? (bytes != null || currentImageUrl != null || currentFileName != null) : (value != null);

  void dispose() => text.dispose();
}

/// One field of the edit form, by datatype (spec 9).
class FieldEditor extends StatefulWidget {
  const FieldEditor({super.key, required this.state, required this.onChanged, this.readOnly = false, this.editUrl});
  final FieldState state;
  final VoidCallback onChanged;
  final bool readOnly;

  /// The admin edit URL for the generic editor's link.
  final String? editUrl;

  @override
  State<FieldEditor> createState() => _FieldEditorState();
}

class _FieldEditorState extends State<FieldEditor> {
  FieldState get s => widget.state;

  void _changed() {
    s.dirty = true;
    s.error = null;
    widget.onChanged();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final l = context.l10n;
    final label = s.def.name + (s.def.required ? ' *' : '');
    final help = s.def.description?.isNotEmpty == true ? s.def.description : null;
    final dt = s.datatype;
    Widget editor;
    InputDecoration deco({String? hint}) => InputDecoration(
          labelText: label,
          helperText: help,
          helperMaxLines: 3,
          hintText: hint,
          errorText: s.error,
        );

    switch (dt) {
      case 'ezstring':
      case 'ezemail':
      case 'ezisbn':
        editor = TextField(
          controller: s.text,
          readOnly: widget.readOnly,
          keyboardType: dt == 'ezemail' ? TextInputType.emailAddress : TextInputType.text,
          maxLength: (s.def.settings['maxLength'] as num?)?.toInt(),
          decoration: deco(),
          onChanged: (_) => _changed(),
        );
      case 'eztext':
        editor = TextField(
          controller: s.text,
          readOnly: widget.readOnly,
          minLines: 3,
          maxLines: 12,
          decoration: deco(),
          onChanged: (_) => _changed(),
        );
      case 'ezxmltext':
      case 'ezrichtext':
        editor = RichTextEditor(controller: s.text, decoration: deco(), readOnly: widget.readOnly, onChanged: _changed);
      case 'ezinteger':
      case 'ezfloat':
        editor = TextField(
          controller: s.text,
          readOnly: widget.readOnly,
          keyboardType: TextInputType.numberWithOptions(decimal: dt == 'ezfloat', signed: true),
          decoration: deco(),
          onChanged: (v) {
            if (dt == 'ezfloat' && v.contains(',')) {
              s.text.value = s.text.value.copyWith(text: v.replaceAll(',', '.'));
            }
            _changed();
          },
        );
      case 'ezboolean':
        editor = SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: help == null ? null : Text(help),
          value: s.text.text == '1',
          onChanged: widget.readOnly
              ? null
              : (v) {
                  s.text.text = v ? '1' : '0';
                  _changed();
                },
        );
      case 'ezdate':
      case 'ezdatetime':
        final ts = int.tryParse(s.text.text);
        final d = ts == null ? null : DateTime.fromMillisecondsSinceEpoch(ts * 1000);
        editor = InputDecorator(
          decoration: deco(),
          child: Row(children: [
            Expanded(
              child: Text(d == null
                  ? '–'
                  : (dt == 'ezdate'
                      ? formatDate(context, d)
                      : '${formatDate(context, d)} ${TimeOfDay.fromDateTime(d).format(context)} (${d.timeZoneName})')),
            ),
            if (!widget.readOnly)
              IconButton(
                tooltip: label,
                icon: const Icon(Icons.calendar_today_outlined),
                onPressed: () async {
                  final now = d ?? DateTime.now();
                  final day = await showDatePicker(
                      context: context, initialDate: now, firstDate: DateTime(1900), lastDate: DateTime(2200));
                  if (day == null || !context.mounted) return;
                  var result = DateTime(day.year, day.month, day.day);
                  if (dt == 'ezdatetime') {
                    final tm = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now));
                    if (tm != null) result = DateTime(day.year, day.month, day.day, tm.hour, tm.minute);
                  }
                  s.text.text = '${result.millisecondsSinceEpoch ~/ 1000}';
                  _changed();
                },
              ),
            if (!widget.readOnly && d != null)
              IconButton(
                tooltip: l.actionRemove,
                icon: const Icon(Icons.clear),
                onPressed: () {
                  s.text.clear();
                  _changed();
                },
              ),
          ]),
        );
      case 'eztime':
        final hm = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s.text.text);
        final tod = hm == null ? null : TimeOfDay(hour: int.parse(hm[1]!), minute: int.parse(hm[2]!));
        editor = InputDecorator(
          decoration: deco(),
          child: Row(children: [
            Expanded(child: Text(tod?.format(context) ?? '–')),
            if (!widget.readOnly)
              IconButton(
                tooltip: label,
                icon: const Icon(Icons.schedule),
                onPressed: () async {
                  final r = await showTimePicker(context: context, initialTime: tod ?? TimeOfDay.now());
                  if (r == null) return;
                  s.text.text = '${r.hour.toString().padLeft(2, '0')}:${r.minute.toString().padLeft(2, '0')}';
                  _changed();
                },
              ),
          ]),
        );
      case 'ezurl':
        final parts = s.text.text.split('|');
        editor = _UrlEditor(
          label: label,
          url: parts.first,
          text: parts.length > 1 ? parts.sublist(1).join('|') : '',
          readOnly: widget.readOnly,
          onChanged: (u, txt) {
            s.text.text = txt.isEmpty ? u : '$u|$txt';
            _changed();
          },
        );
      case 'ezselection':
        final opts = s.def.options;
        final selected = s.text.text.split('|').where((e) => e.isNotEmpty).toSet();
        final multi = s.def.settings['isMultiple'] == true || s.def.settings['multiple'] == true;
        editor = InputDecorator(
          decoration: deco(),
          child: Wrap(spacing: Tokens.space8, runSpacing: Tokens.space8, children: [
            for (final o in opts)
              FilterChip(
                label: Text(o.name),
                selected: selected.contains(o.name),
                onSelected: widget.readOnly
                    ? null
                    : (on) {
                        final next = multi ? {...selected} : <String>{};
                        if (on) {
                          next.add(o.name);
                        } else {
                          next.remove(o.name);
                        }
                        s.text.text = next.join('|');
                        _changed();
                      },
              ),
          ]),
        );
      case 'ezkeyword':
        editor = TextField(
          controller: s.text,
          readOnly: widget.readOnly,
          decoration: deco(hint: 'a, b, c'),
          onChanged: (_) => _changed(),
        );
      case 'ezobjectrelation':
      case 'ezobjectrelationlist':
        final ids = s.text.text.split('-').where((e) => e.isNotEmpty).toList();
        final multi = dt == 'ezobjectrelationlist';
        editor = InputDecorator(
          decoration: deco(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ReorderableListView(
              shrinkWrap: true,
              buildDefaultDragHandles: multi && !widget.readOnly,
              physics: const NeverScrollableScrollPhysics(),
              onReorder: (a, b) {
                if (b > a) b--;
                final x = ids.removeAt(a);
                ids.insert(b, x);
                s.text.text = ids.join('-');
                _changed();
              },
              children: [
                for (final id in ids)
                  ListTile(
                    key: ValueKey('rel$id'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.link),
                    title: RelationName(contentId: int.parse(id)),
                    trailing: widget.readOnly
                        ? null
                        : IconButton(
                            tooltip: l.actionRemove,
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              ids.remove(id);
                              s.text.text = ids.join('-');
                              _changed();
                            },
                          ),
                  ),
              ],
            ),
            if (!widget.readOnly && (multi || ids.isEmpty))
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(l.editorPickContent),
                  onPressed: () async {
                    final picked = await pickContent(context);
                    if (picked == null) return;
                    final next = multi ? [...ids, '${picked.id}'] : ['${picked.id}'];
                    s.text.text = next.toSet().join('-');
                    _changed();
                  },
                ),
              ),
          ]),
        );
      case 'ezimage':
      case 'ezbinaryfile':
      case 'ezmedia':
        editor = _FileEditor(state: s, label: label, help: help, readOnly: widget.readOnly, onChanged: _changed);
      default:
        editor = InputDecorator(
          decoration: deco(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (s.text.text.isNotEmpty) SelectableText(s.text.text, maxLines: 6),
            Text(l.editorGenericField, style: t.textTheme.bodySmall),
            if (widget.editUrl != null)
              TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(widget.editUrl!), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(l.editorEditOnWebsite),
              ),
          ]),
        );
    }
    return Padding(padding: const EdgeInsets.only(bottom: Tokens.space20), child: editor);
  }
}

class _UrlEditor extends StatefulWidget {
  const _UrlEditor({required this.label, required this.url, required this.text, required this.onChanged, this.readOnly = false});
  final String label;
  final String url;
  final String text;
  final bool readOnly;
  final void Function(String url, String text) onChanged;
  @override
  State<_UrlEditor> createState() => _UrlEditorState();
}

class _UrlEditorState extends State<_UrlEditor> {
  late final _u = TextEditingController(text: widget.url);
  late final _t = TextEditingController(text: widget.text);
  @override
  void dispose() {
    _u.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        TextField(
          controller: _u,
          readOnly: widget.readOnly,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(labelText: widget.label, hintText: 'https://'),
          onChanged: (_) => widget.onChanged(_u.text, _t.text),
        ),
        const SizedBox(height: Tokens.space8),
        TextField(
          controller: _t,
          readOnly: widget.readOnly,
          decoration: InputDecoration(labelText: context.l10n.editorLinkLabel),
          onChanged: (_) => widget.onChanged(_u.text, _t.text),
        ),
      ]);
}

class _FileEditor extends StatelessWidget {
  const _FileEditor({required this.state, required this.label, this.help, required this.onChanged, this.readOnly = false});
  final FieldState state;
  final String label;
  final String? help;
  final bool readOnly;
  final VoidCallback onChanged;

  bool get _image => state.datatype == 'ezimage';

  Future<void> _pickImage(BuildContext context, ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, maxWidth: 4096);
    if (x == null) return;
    state
      ..bytes = await x.readAsBytes()
      ..filename = x.name
      ..mimeType = x.mimeType ?? _mimeFromName(x.name);
    onChanged();
  }

  Future<void> _pickFile() async {
    final f = await FilePicker.pickFile(type: _image ? FileType.image : FileType.any);
    if (f == null) return;
    state
      ..bytes = await f.readAsBytes()
      ..filename = f.name
      ..mimeType = _mimeFromName(f.name);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    final camera = _image && !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
    return InputDecorator(
      decoration: InputDecoration(labelText: label, helperText: help, errorText: state.error),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_image && state.bytes != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radiusSm),
            child: Image.memory(state.bytes!, height: 180, fit: BoxFit.cover, semanticLabel: state.alt),
          )
        else if (_image && state.currentImageUrl != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radiusSm),
            child: SizedBox(height: 180, child: NetImage(state.currentImageUrl, alt: state.alt)),
          ),
        if (!_image && (state.filename ?? state.currentFileName) != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.insert_drive_file_outlined),
            title: Text(state.filename ?? state.currentFileName!),
            subtitle: state.bytes != null ? Text(formatBytes(state.bytes!.length)) : null,
          ),
        if (_image && state.bytes != null)
          TextFormField(
            initialValue: state.alt,
            enabled: !readOnly && !state.decorative,
            decoration: InputDecoration(labelText: context.l10n.editorAltText),
            onChanged: (v) {
              state.alt = v;
              onChanged();
            },
          ),
        if (_image && state.bytes != null)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: state.decorative,
            title: Text(context.l10n.editorDecorative),
            onChanged: readOnly
                ? null
                : (v) {
                    state.decorative = v ?? false;
                    onChanged();
                  },
          ),
        if (!readOnly)
          Wrap(spacing: Tokens.space8, children: [
            if (camera)
              OutlinedButton.icon(
                onPressed: () => _pickImage(context, ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(l.editorTakePhoto),
              ),
            OutlinedButton.icon(
              onPressed: () => _image && camera ? _pickImage(context, ImageSource.gallery) : _pickFile(),
              icon: Icon(_image ? Icons.image_outlined : Icons.attach_file),
              label: Text(_image ? l.editorPickImage : l.editorPickFile),
            ),
            if (state.bytes != null)
              TextButton(
                onPressed: () {
                  state
                    ..bytes = null
                    ..filename = null;
                  onChanged();
                },
                child: Text(l.editorRemoveFile),
              ),
          ]),
        if (state.bytes != null) Text(formatBytes(state.bytes!.length), style: t.textTheme.bodySmall),
      ]),
    );
  }
}

String? _mimeFromName(String name) {
  final ext = name.split('.').last.toLowerCase();
  const m = {
    'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp',
    'heic': 'image/heic', 'pdf': 'application/pdf', 'mp4': 'video/mp4', 'mp3': 'audio/mpeg', 'txt': 'text/plain',
  };
  return m[ext];
}

String? mimeFromName(String name) => _mimeFromName(name);

/// The rich text editor: a toolbar that writes the light markup (spec 9 Core: paragraphs, headings, bold,
/// italic, link, lists, quote), sent to the kernel as simple HTML.
class RichTextEditor extends StatelessWidget {
  const RichTextEditor({super.key, required this.controller, required this.decoration, required this.onChanged, this.readOnly = false});
  final TextEditingController controller;
  final InputDecoration decoration;
  final VoidCallback onChanged;
  final bool readOnly;

  void _wrap(String left, String right) {
    final sel = controller.selection;
    final text = controller.text;
    if (!sel.isValid) {
      controller.text = '$text$left$right';
    } else {
      final inner = sel.textInside(text);
      controller.value = TextEditingValue(
        text: sel.textBefore(text) + left + inner + right + sel.textAfter(text),
        selection: TextSelection.collapsed(offset: sel.start + left.length + inner.length + right.length),
      );
    }
    onChanged();
  }

  void _prefixLine(String prefix) {
    final sel = controller.selection;
    final text = controller.text;
    final pos = sel.isValid ? sel.start : text.length;
    final lineStart = text.lastIndexOf('\n', pos > 0 ? pos - 1 : 0) + 1;
    controller.value = TextEditingValue(
      text: text.substring(0, lineStart) + prefix + text.substring(lineStart),
      selection: TextSelection.collapsed(offset: pos + prefix.length),
    );
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget b(IconData i, String tip, VoidCallback f) => IconButton(tooltip: tip, icon: Icon(i), onPressed: readOnly ? null : f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!readOnly)
        Wrap(children: [
          b(Icons.format_bold, l.editorRichBold, () => _wrap('**', '**')),
          b(Icons.format_italic, l.editorRichItalic, () => _wrap('*', '*')),
          b(Icons.title, l.editorRichHeading, () => _prefixLine('## ')),
          b(Icons.format_list_bulleted, l.editorRichList, () => _prefixLine('- ')),
          b(Icons.format_list_numbered, l.editorRichNumbered, () => _prefixLine('1. ')),
          b(Icons.format_quote, l.editorRichQuote, () => _prefixLine('> ')),
          b(Icons.link, l.editorRichLink, () => _wrap('[', '](https://)')),
        ]),
      TextField(
        controller: controller,
        readOnly: readOnly,
        minLines: 6,
        maxLines: 30,
        keyboardType: TextInputType.multiline,
        decoration: decoration.copyWith(helperText: decoration.helperText ?? l.editorRichHelp, helperMaxLines: 3),
        onChanged: (_) => onChanged(),
      ),
    ]);
  }
}
