// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api/errors.dart';
import '../core/api/image_url.dart';
import '../core/api/models.dart';
import '../core/api/site_api.dart';
import '../core/app_state.dart';
import '../design/theme.dart';
import '../l10n/app_localizations.dart';

extension L10nX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
  AppState get app => AppScope.of(this);
}

/// The message of an error kind (spec 15: the same wording keys on every platform).
String errorText(BuildContext context, Object error) {
  final l = context.l10n;
  if (error is! ApiError) return l.errorUnknown;
  switch (error.kind) {
    case ApiErrorKind.network:
      return l.errorNetwork;
    case ApiErrorKind.unauthorized:
      return l.errorUnauthorized;
    case ApiErrorKind.forbidden:
      return l.errorForbidden;
    case ApiErrorKind.notFound:
      return l.errorNotFound;
    case ApiErrorKind.rateLimited:
      return l.errorRateLimited(error.retryAfter?.inSeconds ?? 30);
    case ApiErrorKind.badInput:
      return error.message ?? l.errorBadInput;
    case ApiErrorKind.conflict:
      return l.errorConflict;
    case ApiErrorKind.disabled:
      return l.errorDisabled;
    case ApiErrorKind.server:
      return l.errorServer(error.requestId ?? '–');
    case ApiErrorKind.unknown:
      return error.message ?? l.errorUnknown;
  }
}

void showSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

/// Shows the error of an action (a write) as a snackbar.
void showError(BuildContext context, Object e) => showSnack(context, errorText(context, e));

/// Loads data stale-while-revalidate (spec 8): paints the cached answer at once, then the network answer.
class SwrBuilder<T> extends StatefulWidget {
  const SwrBuilder({
    super.key,
    required this.load,
    required this.builder,
    this.empty,
    this.isEmpty,
    this.reloadKey,
  });

  /// `cached: true` reads only the store.
  final Future<Fetched<T>> Function({required bool cached}) load;
  final Widget Function(BuildContext context, T value, Freshness freshness, Future<void> Function() reload) builder;
  final Widget? empty;
  final bool Function(T value)? isEmpty;
  final Object? reloadKey;

  @override
  State<SwrBuilder<T>> createState() => _SwrBuilderState<T>();
}

class _SwrBuilderState<T> extends State<SwrBuilder<T>> {
  Fetched<T>? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void didUpdateWidget(covariant SwrBuilder<T> old) {
    super.didUpdateWidget(old);
    if (old.reloadKey != widget.reloadKey) {
      _data = null;
      unawaited(_run());
    }
  }

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final c = await widget.load(cached: true);
      if (mounted && _data == null) setState(() => _data = c);
    } catch (_) {
      // nothing stored yet
    }
    try {
      final f = await SiteApi.guard(() => widget.load(cached: false));
      if (mounted) setState(() => _data = f);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) {
      if (_error != null) return ErrorView(error: _error!, onRetry: _run);
      return const LoadingView();
    }
    if (widget.isEmpty?.call(d.value) == true && widget.empty != null && !_loading) {
      return RefreshIndicator(
        onRefresh: _run,
        child: ListView(children: [const SizedBox(height: 80), widget.empty!]),
      );
    }
    final offline = _error is ApiError && (_error as ApiError).kind == ApiErrorKind.network;
    return Column(
      children: [
        if (offline || d.freshness.offline) const OfflineBanner(),
        Expanded(child: widget.builder(context, d.value, d.freshness, _run)),
      ],
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(padding: EdgeInsets.all(Tokens.space32), child: CircularProgressIndicator()),
      );
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});
  final Object error;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final net = error is ApiError && (error as ApiError).kind == ApiErrorKind.network;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Tokens.space24),
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(net ? Icons.cloud_off : Icons.error_outline, size: 48, color: t.colorScheme.error),
              const SizedBox(height: Tokens.space16),
              Text(errorText(context, error), textAlign: TextAlign.center, style: t.textTheme.bodyLarge),
              if (onRetry != null) ...[
                const SizedBox(height: Tokens.space16),
                FilledButton.tonal(onPressed: onRetry, child: Text(context.l10n.actionRetry)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.text, this.icon = Icons.inbox_outlined, this.action});
  final String text;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Tokens.space24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(child: Icon(icon, size: 48, color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: Tokens.space16),
            Text(text, textAlign: TextAlign.center, style: t.textTheme.bodyLarge),
            if (action != null) ...[const SizedBox(height: Tokens.space16), action!],
          ],
        ),
      ),
    );
  }
}

/// The card shown when a feature set is off (spec 15: explain, never a broken screen).
class FeatureOffView extends StatelessWidget {
  const FeatureOffView({super.key, required this.setting});
  final String setting;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(Tokens.space24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.info_outline, color: t.colorScheme.primary),
                  const SizedBox(width: Tokens.space12),
                  Expanded(child: Text(l.featureOffTitle, style: t.textTheme.titleMedium)),
                ]),
                const SizedBox(height: Tokens.space12),
                SelectableText(l.featureOffBody(setting), style: t.textTheme.bodyMedium),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Material(
        color: t.colorScheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.space16, vertical: Tokens.space8),
          child: Row(children: [
            const Icon(Icons.cloud_off, size: 18),
            const SizedBox(width: Tokens.space8),
            Expanded(child: Text(context.l10n.offlineBanner, style: t.textTheme.labelMedium)),
          ]),
        ),
      ),
    );
  }
}

/// A network image of a site, with a semantic label (alt text) or excluded from semantics when decorative.
///
/// On the web the image is shown through an HTML `<img>` element ([WebHtmlElementStrategy.prefer]). The
/// CanvasKit renderer otherwise fetches the bytes itself, which CORS blocks for every site that does not send
/// `Access-Control-Allow-Origin` for its storage files, and the image stays blank. An `<img>` needs no CORS.
/// Relative and `http:` addresses are resolved against the current site ([resolveImageUrl]). While loading a
/// neutral box is shown; when the image cannot be loaded, a visible placeholder with the alt text.
class NetImage extends StatelessWidget {
  const NetImage(this.url, {super.key, this.alt, this.fit = BoxFit.cover, this.width, this.height});
  final String? url;
  final String? alt;
  final BoxFit fit;
  final double? width;
  final double? height;

  /// How the web build shows network images (no effect on the other platforms).
  static const webStrategy = WebHtmlElementStrategy.prefer;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final app = AppScope.maybeOf(context);
    final resolved = resolveImageUrl(url, base: app?.site?.baseUrl);
    Widget box(IconData icon, {bool failed = false}) => Container(
          key: failed ? const ValueKey('net-image-failed') : const ValueKey('net-image-placeholder'),
          width: width,
          height: height,
          color: t.colorScheme.surfaceContainerHigh,
          padding: const EdgeInsets.all(Tokens.space8),
          alignment: Alignment.center,
          child: LayoutBuilder(builder: (_, c) {
            final label = alt?.trim() ?? '';
            final roomForText = failed && label.isNotEmpty && c.maxHeight >= 64 && c.maxWidth >= 96;
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: t.colorScheme.onSurfaceVariant),
              if (roomForText) ...[
                const SizedBox(height: Tokens.space4),
                Flexible(
                  child: Text(label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ),
              ],
            ]);
          }),
        );
    if (resolved == null || (app?.dataSaver ?? false) && _cellular) {
      return ExcludeSemantics(child: box(Icons.image_outlined));
    }
    return Image.network(
      resolved,
      fit: fit,
      width: width,
      height: height,
      semanticLabel: alt,
      excludeFromSemantics: alt == null || alt!.isEmpty,
      webHtmlElementStrategy: webStrategy,
      errorBuilder: (_, __, ___) => Semantics(
        label: alt,
        image: true,
        excludeSemantics: true,
        child: box(Icons.broken_image_outlined, failed: true),
      ),
      loadingBuilder: (c, child, p) => p == null ? child : ExcludeSemantics(child: box(Icons.image_outlined)),
    );
  }

  // Connectivity type is not known without a plugin; data saver then applies everywhere.
  static const _cellular = true;
}

String formatDate(BuildContext context, DateTime? d) {
  if (d == null) return '';
  return DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag()).format(d.toLocal());
}

String formatBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

/// A list row for a content item: thumbnail, name, class, date (spec R2).
class ItemTile extends StatelessWidget {
  const ItemTile({super.key, required this.item, this.onTap, this.trailing, this.showHidden = false});
  final Item item;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool showHidden;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final img = item.firstImage;
    final hidden = showHidden && (item.location?.hidden ?? false);
    return ListTile(
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(Tokens.radiusSm),
        child: SizedBox(
          width: 56,
          height: 56,
          child: img != null
              ? NetImage(img.urlFor(context.app.config.thumbnailAlias))
              : Container(
                  color: t.colorScheme.surfaceContainerHigh,
                  child: Icon(Icons.article_outlined, color: t.colorScheme.onSurfaceVariant),
                ),
        ),
      ),
      title: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [item.className, formatDate(context, item.modified ?? item.published), if (hidden) context.l10n.contentHidden]
            .where((s) => s.isNotEmpty)
            .join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing ?? const Icon(Icons.chevron_right),
    );
  }
}

/// A large card for the home screen (spec R1).
class ItemCard extends StatelessWidget {
  const ItemCard({super.key, required this.item, required this.onTap});
  final Item item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final img = item.firstImage;
    final summary = item.summary;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (img != null)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: NetImage(img.urlFor(context.app.config.imageAlias), alt: img.alt),
              ),
            Padding(
              padding: const EdgeInsets.all(Tokens.space16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.className.toUpperCase(),
                      style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.primary, letterSpacing: 0.8)),
                  const SizedBox(height: Tokens.space4),
                  Text(item.name, style: t.textTheme.titleMedium),
                  if (summary != null) ...[
                    const SizedBox(height: Tokens.space8),
                    Text(summary, maxLines: 3, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Constrains reading content to the reading column of the tokens.
class ReadingColumn extends StatelessWidget {
  const ReadingColumn({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: Tokens.readingColumn), child: child),
      );
}

Future<bool> confirm(BuildContext context, String text, {String? ok}) async {
  final l = context.l10n;
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.actionCancel)),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok ?? l.actionOk)),
      ],
    ),
  );
  return r ?? false;
}
