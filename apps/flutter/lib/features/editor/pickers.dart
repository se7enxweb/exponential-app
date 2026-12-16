// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/api/site_api.dart';
import '../../design/theme.dart';
import '../../widgets/common.dart';
import '../reader/reader_screens.dart';

/// Picks a location in the tree (E2 parent, E4 folder, E5 add/move).
Future<Item?> pickLocation(BuildContext context, {int? startAt}) => Navigator.of(context).push<Item>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (c) => Scaffold(
          appBar: AppBar(title: Text(c.l10n.editorPickParent)),
          body: BrowseScreen(locationId: startAt, picker: true, onPick: (it) => Navigator.pop(c, it)),
        ),
      ),
    );

/// Picks content by search or by browsing (relation fields).
Future<Item?> pickContent(BuildContext context) => Navigator.of(context).push<Item>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => const _ContentPicker()),
    );

class _ContentPicker extends StatefulWidget {
  const _ContentPicker();
  @override
  State<_ContentPicker> createState() => _ContentPickerState();
}

class _ContentPickerState extends State<_ContentPicker> {
  final _q = TextEditingController();
  Timer? _t;
  List<Item> _items = const [];
  bool _loading = false;

  @override
  void dispose() {
    _t?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.length < 2) return;
    setState(() => _loading = true);
    try {
      final f = await SiteApi.guard(() => context.app.api.search(q, limit: 30));
      if (mounted) setState(() => _items = f.value.items);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.editorPickContent),
        actions: [
          IconButton(
            tooltip: l.navBrowse,
            icon: const Icon(Icons.account_tree_outlined),
            onPressed: () async {
              final it = await pickLocation(context);
              if (it != null && context.mounted) Navigator.pop(context, it);
            },
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(Tokens.space16),
          child: TextField(
            controller: _q,
            autofocus: true,
            decoration: InputDecoration(hintText: l.searchHint, prefixIcon: const Icon(Icons.search)),
            onChanged: (_) {
              _t?.cancel();
              _t = Timer(const Duration(milliseconds: 300), _search);
            },
            onSubmitted: (_) => _search(),
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: ListView(children: [
            for (final it in _items) ItemTile(item: it, onTap: () => Navigator.pop(context, it), trailing: const Icon(Icons.add)),
          ]),
        ),
      ]),
    );
  }
}

/// Shows the name of a related object.
class RelationName extends StatefulWidget {
  const RelationName({super.key, required this.contentId});
  final int contentId;
  @override
  State<RelationName> createState() => _RelationNameState();
}

class _RelationNameState extends State<RelationName> {
  String? _name;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final f = await SiteApi.guard(() => context.app.api.content(widget.contentId));
        if (mounted) setState(() => _name = f.value.name);
      } catch (_) {
        if (mounted) setState(() => _name = '#${widget.contentId}');
      }
    });
  }

  @override
  Widget build(BuildContext context) => Text(_name ?? '#${widget.contentId}');
}
