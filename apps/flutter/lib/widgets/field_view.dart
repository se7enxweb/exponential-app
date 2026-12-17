// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api/image_url.dart';
import '../core/api/models.dart';
import '../design/theme.dart';
import 'common.dart';

/// Field names that are page metadata, not content, and are not rendered in the reader.
const _skip = {'metadata', 'seo', 'css_class', 'internal_redirect', 'external_redirect', 'url_text'};

/// Renders the fields of an item in answer order (the class order), each by the shape of its value
/// (spec R3, section 10). The title field is skipped when it equals the item name.
class FieldsView extends StatelessWidget {
  const FieldsView({super.key, required this.item, this.onImageTap});
  final Item item;
  final void Function(List<ImageValue> images, int index)? onImageTap;

  @override
  Widget build(BuildContext context) {
    final images = item.fields.values.map(ImageValue.tryParse).whereType<ImageValue>().where((i) => i.url != null).toList();
    final children = <Widget>[];
    var firstImageSkipped = false;
    for (final e in item.fields.entries) {
      final k = e.key;
      final v = e.value;
      if (_skip.contains(k) || v == null) continue;
      if (v is String && (v.trim().isEmpty || v == item.name)) continue;
      if (k.startsWith('teaser_') || k.startsWith('short_')) continue;
      final img = ImageValue.tryParse(v);
      if (img != null && !firstImageSkipped && images.isNotEmpty && img.url == images.first.url) {
        // the hero shows the first image already
        firstImageSkipped = true;
        continue;
      }
      final w = _render(context, k, v, images);
      if (w != null) {
        children
          ..add(w)
          ..add(const SizedBox(height: Tokens.space16));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget? _render(BuildContext context, String key, Object v, List<ImageValue> images) {
    final t = Theme.of(context);
    final img = ImageValue.tryParse(v);
    if (img != null) {
      if (img.url == null) return null;
      final i = images.indexWhere((x) => x.url == img.url);
      return Semantics(
        button: onImageTap != null,
        child: GestureDetector(
          onTap: onImageTap == null ? null : () => onImageTap!(images, i < 0 ? 0 : i),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radiusMd),
            child: AspectRatio(
              aspectRatio: (img.width != null && img.height != null && img.height! > 0) ? img.width! / img.height! : 16 / 9,
              child: NetImage(img.urlFor(context.app.config.imageAlias), alt: img.alt),
            ),
          ),
        ),
      );
    }
    if (v is Map && (v.containsKey('html') || v.containsKey('xml'))) {
      final html = v['html'] as String?;
      if (html == null || html.trim().isEmpty) return null;
      return RichTextView(html: html);
    }
    if (v is Map && v['url'] is String && (v.containsKey('fileName') || v.containsKey('fileSize') || v.containsKey('size'))) {
      final name = (v['fileName'] ?? v['originalFilename'] ?? context.l10n.contentOpenFile).toString();
      return OutlinedButton.icon(
        onPressed: () => launchUrl(Uri.parse(v['url'] as String), mode: LaunchMode.externalApplication),
        icon: const Icon(Icons.download),
        label: Text(name, overflow: TextOverflow.ellipsis),
      );
    }
    if (v is Map && v['url'] is String) {
      final text = (v['text'] ?? v['label'] ?? v['url']).toString();
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () => launchUrl(Uri.parse(v['url'] as String), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: Text(text),
        ),
      );
    }
    if (v is Map && v['latitude'] != null && v['longitude'] != null) {
      final lat = v['latitude'], lon = v['longitude'];
      return OutlinedButton.icon(
        onPressed: () => launchUrl(Uri.parse('https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=15/$lat/$lon'),
            mode: LaunchMode.externalApplication),
        icon: const Icon(Icons.map_outlined),
        label: Text((v['address'] ?? '$lat, $lon').toString()),
      );
    }
    if (v is Map && v['id'] is num && v['name'] is String) {
      return _RelationCard(name: v['name'] as String, contentId: (v['id'] as num).toInt(), className: v['className'] as String?);
    }
    if (v is List) {
      if (v.isEmpty) return null;
      if (v.every((e) => e is Map && e['id'] is num && e['name'] is String)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in v.cast<Map>())
              Padding(
                padding: const EdgeInsets.only(bottom: Tokens.space8),
                child: _RelationCard(name: e['name'] as String, contentId: (e['id'] as num).toInt(), className: e['className'] as String?),
              ),
          ],
        );
      }
      if (v.every((e) => e is String)) {
        return Wrap(
          spacing: Tokens.space8,
          runSpacing: Tokens.space8,
          children: [
            for (final s in v.cast<String>())
              ActionChip(label: Text(s), onPressed: () => context.go('/search?q=${Uri.encodeQueryComponent(s)}')),
          ],
        );
      }
      if (v.every((e) => e is Map && e['name'] != null)) {
        return Text(v.map((e) => (e as Map)['name']).join(', '), style: t.textTheme.bodyMedium);
      }
      return null;
    }
    if (v is bool) return null;
    if (v is num) return null;
    if (v is String) {
      final d = DateTime.tryParse(v);
      if (d != null && v.length >= 10 && v.contains('-')) {
        return Text(formatDate(context, d), style: t.textTheme.bodyMedium);
      }
      if (v.contains('|#')) return null; // a raw serialized value (tags) the contract does not convert, see G11
      return SelectableText(v, style: t.textTheme.bodyLarge);
    }
    return null;
  }
}

class _RelationCard extends StatelessWidget {
  const _RelationCard({required this.name, required this.contentId, this.className});
  final String name;
  final int contentId;
  final String? className;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: const Icon(Icons.link),
          title: Text(name),
          subtitle: className == null ? null : Text(className!),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/content/$contentId'),
        ),
      );
}

/// Native rendering of the `html` form of rich text (spec 10). Links to the same site open inside the app.
class RichTextView extends StatelessWidget {
  const RichTextView({super.key, required this.html});
  final String html;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final app = context.app;
    final host = app.site?.host;
    return HtmlWidget(
      html,
      textStyle: t.textTheme.bodyLarge?.copyWith(height: 28 / 18, fontSize: 18),
      // Images of rich text go through NetImage: their sources are relative to the site, and on the web they
      // need an <img> element, as CORS blocks the renderer's own fetch of a site's storage files.
      customWidgetBuilder: (e) {
        if (e.localName != 'img') return null;
        final src = resolveImageUrl(e.attributes['src'], base: app.site?.baseUrl);
        if (src == null) return null;
        final w = double.tryParse(e.attributes['width'] ?? '');
        final h = double.tryParse(e.attributes['height'] ?? '');
        final alt = e.attributes['alt'] ?? e.attributes['title'];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: Tokens.space8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Tokens.radiusSm),
            child: w != null && h != null && w > 0 && h > 0
                ? AspectRatio(aspectRatio: w / h, child: NetImage(src, alt: alt, fit: BoxFit.contain))
                : NetImage(src, alt: alt, fit: BoxFit.contain),
          ),
        );
      },
      customStylesBuilder: (e) {
        switch (e.localName) {
          case 'table':
            return {'border-collapse': 'collapse'};
          case 'td':
          case 'th':
            return {'border': '1px solid #8C95A4', 'padding': '6px'};
          case 'blockquote':
            return {'margin': '0 0 0 12px', 'padding-left': '12px', 'border-left': '3px solid #8C95A4'};
          case 'pre':
          case 'code':
            return {'font-family': 'monospace'};
        }
        return null;
      },
      onTapUrl: (url) async {
        final u = Uri.tryParse(url);
        if (u == null) return false;
        if ((u.host.isEmpty || u.host == host) && context.mounted) {
          final path = u.path.isEmpty ? '/' : u.path;
          context.push('/path${path.startsWith('/') ? path : '/$path'}');
          return true;
        }
        return launchUrl(u, mode: LaunchMode.externalApplication);
      },
    );
  }
}
