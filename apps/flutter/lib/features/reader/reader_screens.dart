// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/models.dart';
import '../../core/api/site_api.dart';
import '../../core/app_state.dart';
import '../../design/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/field_view.dart';

/// R1 Home: the site root, its hero and its children as cards.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final site = app.site!;
    return SwrBuilder<(Item, ItemPage)>(
      reloadKey: site.id,
      load: ({required cached}) async {
        final root = await app.api.resolve('/', cached: cached);
        final kids = await app.api.children(root.value.locationId!, cached: cached, limit: 24);
        return Fetched((root.value, kids.value), root.freshness);
      },
      builder: (context, v, fresh, reload) {
        final (root, page) = v;
        final hero = root.firstImage;
        return RefreshIndicator(
          onRefresh: reload,
          child: LayoutBuilder(builder: (context, c) {
            final cols = c.maxWidth >= Tokens.breakpointExpanded ? 3 : (c.maxWidth >= Tokens.breakpointMedium ? 2 : 1);
            return CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Tokens.space16, Tokens.space24, Tokens.space16, Tokens.space16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Semantics(
                      header: true,
                      child: Text(root.name, style: Theme.of(context).textTheme.displaySmall),
                    ),
                    if (root.summary != null) ...[
                      const SizedBox(height: Tokens.space8),
                      Text(root.summary!, style: Theme.of(context).textTheme.bodyLarge),
                    ],
                  ]),
                ),
              ),
              if (hero != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Tokens.space16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(Tokens.radiusLg),
                      child: AspectRatio(aspectRatio: 21 / 9, child: NetImage(hero.urlFor(app.config.imageAlias), alt: hero.alt)),
                    ),
                  ),
                ),
              if (page.items.isEmpty)
                SliverToBoxAdapter(child: EmptyView(text: context.l10n.emptyHome))
              else
                SliverPadding(
                  padding: const EdgeInsets.all(Tokens.space16),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: Tokens.space16,
                      crossAxisSpacing: Tokens.space16,
                      mainAxisExtent: 340 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) {
                        final it = page.items[i];
                        return ItemCard(item: it, onTap: () => context.push('/location/${it.locationId}'));
                      },
                      childCount: page.items.length,
                    ),
                  ),
                ),
            ]);
          }),
        );
      },
    );
  }
}

/// R2 Browse: children of a location with breadcrumb and infinite scroll.
class BrowseScreen extends StatefulWidget {
  const BrowseScreen({super.key, this.locationId, this.picker = false, this.onPick});
  final int? locationId;

  /// Picker mode (E2, E5, E4): a button chooses the current location.
  final bool picker;
  final void Function(Item location)? onPick;

  @override
  State<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends State<BrowseScreen> {
  int? _id;
  Item? _current;
  final List<Item> _items = [];
  String? _cursor;
  bool _more = true;
  bool _loading = false;
  Object? _error;
  bool _offline = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _id = widget.locationId;
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) unawaited(_loadMore());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _open(_id));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open(int? id) async {
    final app = context.app;
    setState(() {
      _error = null;
      _items.clear();
      _cursor = null;
      _more = true;
      _current = null;
    });
    try {
      final f = id == null ? await SiteApi.guard(() => app.api.resolve('/')) : await SiteApi.guard(() => app.api.location(id));
      if (!mounted) return;
      setState(() {
        _current = f.value;
        _id = f.value.locationId;
        _offline = f.freshness.offline;
      });
      await _loadMore();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || !_more || _id == null) return;
    _loading = true;
    try {
      final f = await SiteApi.guard(() => context.app.api.children(_id!, cursor: _cursor, offset: _cursor == null ? _items.length : null));
      if (!mounted) return;
      setState(() {
        _items.addAll(f.value.items);
        _cursor = f.value.nextCursor;
        _more = f.value.hasMore && f.value.items.isNotEmpty;
        _offline = _offline || f.freshness.offline;
      });
    } catch (e) {
      if (mounted && _items.isEmpty) setState(() => _error = e);
    } finally {
      _loading = false;
    }
  }

  void _go(Item it) {
    if (widget.picker) {
      unawaited(_open(it.locationId));
    } else {
      context.push('/location/${it.locationId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    if (_error != null) return ErrorView(error: _error!, onRetry: () => _open(_id));
    final cur = _current;
    if (cur == null) return const LoadingView();
    final app = context.app;
    final root = app.caps.session?.rootNodeId;
    final path = cur.location?.pathIds ?? const <int>[];
    final rootIdx = root == null ? -1 : path.indexOf(root);
    final crumbs = rootIdx >= 0 ? path.sublist(rootIdx) : path;
    return Column(children: [
      if (_offline) const OfflineBanner(),
      Semantics(
        label: l.breadcrumbLabel,
        container: true,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Tokens.space8),
          child: Row(children: [
            for (var i = 0; i < crumbs.length; i++) ...[
              if (i > 0) const ExcludeSemantics(child: Icon(Icons.chevron_right, size: 18)),
              TextButton(
                onPressed: crumbs[i] == cur.locationId ? null : () => _open(crumbs[i]),
                child: Text(crumbs[i] == cur.locationId ? cur.name : (i == 0 ? l.navHome : '…')),
              ),
            ],
          ]),
        ),
      ),
      if (widget.picker)
        Padding(
          padding: const EdgeInsets.all(Tokens.space8),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => widget.onPick?.call(cur),
              icon: const Icon(Icons.check),
              label: Text('${l.editorPickHere}: ${cur.name}'),
            ),
          ),
        ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => _open(_id),
          child: _items.isEmpty && !_more
              ? ListView(children: [const SizedBox(height: 60), EmptyView(text: l.emptyChildren)])
              : ListView.separated(
                  controller: _scroll,
                  itemCount: _items.length + (_more ? 1 : 0),
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    if (i >= _items.length) return const LoadingView();
                    final it = _items[i];
                    return ItemTile(item: it, onTap: () => _go(it), showHidden: app.mode != AppMode.reader);
                  },
                ),
        ),
      ),
    ]);
  }
}

/// R3 Content: the fields, actions and children of a location or object.
class ContentScreen extends StatelessWidget {
  const ContentScreen({super.key, this.locationId, this.contentId, this.urlPath});
  final int? locationId;
  final int? contentId;
  final String? urlPath;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Scaffold(
      body: SwrBuilder<Item>(
        reloadKey: '$locationId/$contentId/$urlPath',
        load: ({required cached}) {
          if (locationId != null) return app.api.location(locationId!, cached: cached);
          if (contentId != null) return app.api.content(contentId!, cached: cached);
          return app.api.resolve(urlPath ?? '/', cached: cached);
        },
        builder: (context, item, fresh, reload) => _ContentBody(item: item, fresh: fresh, reload: reload),
      ),
    );
  }
}

class _ContentBody extends StatelessWidget {
  const _ContentBody({required this.item, required this.fresh, required this.reload});
  final Item item;
  final Freshness fresh;
  final Future<void> Function() reload;

  void _gallery(BuildContext context, List<ImageValue> images, int index) {
    Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => GalleryScreen(images: images, initial: index),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final l = context.l10n;
    final t = Theme.of(context);
    final hero = item.firstImage;
    final bookmarked = app.isBookmarked(item.id);
    final pinned = app.isPinned(item.id);
    final editor = app.caps.canEdit && app.config.editorMode;
    final actions = <Widget>[
      if (app.config.share && item.url != null)
        IconButton(
          tooltip: l.actionShare,
          icon: const Icon(Icons.share_outlined),
          onPressed: () => SharePlus.instance.share(ShareParams(uri: Uri.parse(item.url!), subject: item.name)),
        ),
      if (app.config.bookmarks)
        IconButton(
          tooltip: bookmarked ? l.actionRemoveBookmark : l.actionBookmark,
          icon: Icon(bookmarked ? Icons.bookmark : Icons.bookmark_border),
          onPressed: () => app.toggleBookmark(item),
        ),
      PopupMenuButton<String>(
        onSelected: (v) async {
          switch (v) {
            case 'browser':
              await launchUrl(Uri.parse(item.url!), mode: LaunchMode.externalApplication);
            case 'copy':
              await Clipboard.setData(ClipboardData(text: item.url!));
              if (context.mounted) showSnack(context, l.linkCopied);
            case 'offline':
              await app.setPinned(item, !pinned);
            case 'edit':
              if (context.mounted) context.push('/edit/${item.id}/0?language=${item.language}');
            case 'versions':
              if (context.mounted) context.push('/edit/${item.id}/versions');
            case 'locations':
              if (context.mounted) context.push('/edit/${item.id}/locations');
            case 'translations':
              if (context.mounted) context.push('/edit/${item.id}/translations');
          }
        },
        itemBuilder: (_) => [
          if (item.url != null) PopupMenuItem(value: 'browser', child: Text(l.actionOpenInBrowser)),
          if (item.url != null) PopupMenuItem(value: 'copy', child: Text(l.actionCopyLink)),
          if (app.config.offline)
            PopupMenuItem(value: 'offline', child: Text(pinned ? l.actionRemoveOffline : l.actionSaveOffline)),
          if (editor) ...[
            const PopupMenuDivider(),
            PopupMenuItem(value: 'edit', child: Text(l.actionEdit)),
            PopupMenuItem(value: 'versions', child: Text(l.actionVersions)),
            PopupMenuItem(value: 'locations', child: Text(l.actionLocations)),
            PopupMenuItem(value: 'translations', child: Text(l.actionTranslations)),
          ],
        ],
      ),
    ];
    return RefreshIndicator(
      onRefresh: reload,
      child: CustomScrollView(slivers: [
        // The title and actions stay on the app bar's own surface; the main photo follows below it. Drawn over the
        // photo, they had no contrast to rely on (a light photo under the dark title of the light theme).
        SliverAppBar(
          pinned: true,
          title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: actions,
        ),
        if (hero != null)
          SliverToBoxAdapter(
            child: GestureDetector(
              key: const ValueKey('content-hero'),
              onTap: () => _gallery(context,
                  item.fields.values.map(ImageValue.tryParse).whereType<ImageValue>().where((i) => i.url != null).toList(), 0),
              child: SizedBox(height: 280, child: NetImage(hero.urlFor(app.config.imageAlias), alt: hero.alt)),
            ),
          ),
        SliverToBoxAdapter(
          child: ReadingColumn(
            child: Padding(
              padding: const EdgeInsets.all(Tokens.space16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text(item.name, style: t.textTheme.headlineMedium)),
                const SizedBox(height: Tokens.space8),
                Text(
                  [
                    item.className,
                    if (item.published != null) l.contentPublished(formatDate(context, item.published)),
                    if (item.languages.length > 1) item.languages.join(', '),
                  ].join(' · '),
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
                if (fresh.fromCache && fresh.fetchedAt != null)
                  Text(l.updatedAgo(formatDate(context, fresh.fetchedAt)), style: t.textTheme.labelSmall),
                const SizedBox(height: Tokens.space24),
                FieldsView(item: item, onImageTap: (imgs, i) => _gallery(context, imgs, i)),
              ]),
            ),
          ),
        ),
        if (item.locationId != null) _ChildrenSliver(locationId: item.locationId!),
        const SliverToBoxAdapter(child: SizedBox(height: Tokens.space48)),
      ]),
    );
  }
}

class _ChildrenSliver extends StatefulWidget {
  const _ChildrenSliver({required this.locationId});
  final int locationId;
  @override
  State<_ChildrenSliver> createState() => _ChildrenSliverState();
}

class _ChildrenSliverState extends State<_ChildrenSliver> {
  List<Item>? _items;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final f = await SiteApi.guard(() => context.app.api.children(widget.locationId, limit: 25));
        if (mounted) setState(() => _items = f.value.items);
      } catch (_) {
        if (mounted) setState(() => _items = const []);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null || items.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    return SliverToBoxAdapter(
      child: ReadingColumn(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Tokens.space16),
            child: Semantics(
              header: true,
              child: Text(context.l10n.contentChildren, style: Theme.of(context).textTheme.titleLarge),
            ),
          ),
          for (final it in items) ItemTile(item: it, onTap: () => context.push('/location/${it.locationId}')),
        ]),
      ),
    );
  }
}

/// Full-screen images with zoom and swipe (spec R3).
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key, required this.images, this.initial = 0});
  final List<ImageValue> images;
  final int initial;
  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late int _i = widget.initial;
  late final _pc = PageController(initialPage: widget.initial);

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final img = widget.images[_i];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(context.l10n.contentImageCount(_i + 1, widget.images.length)),
      ),
      body: Column(children: [
        Expanded(
          child: PageView.builder(
            controller: _pc,
            itemCount: widget.images.length,
            onPageChanged: (i) => setState(() => _i = i),
            itemBuilder: (_, i) => InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(child: NetImage(widget.images[i].url, alt: widget.images[i].alt, fit: BoxFit.contain)),
            ),
          ),
        ),
        if (img.alt != null && img.alt!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(Tokens.space16),
            child: Text(img.alt!, style: const TextStyle(color: Colors.white)),
          ),
      ]),
    );
  }
}

/// R4 Search.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialQuery});
  final String? initialQuery;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _q = TextEditingController(text: widget.initialQuery ?? '');
  Timer? _debounce;
  ItemPage? _page;
  bool _loading = false;
  bool _offline = false;
  String? _class;
  List<String> _offlineHits = const [];

  @override
  void initState() {
    super.initState();
    if ((widget.initialQuery ?? '').length >= 2) WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed(String s) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _run);
  }

  Future<void> _run() async {
    final q = _q.text.trim();
    if (q.length < 2) {
      setState(() => _page = null);
      return;
    }
    setState(() => _loading = true);
    final app = context.app;
    try {
      final f = await SiteApi.guard(() => app.api.search(q, classes: _class));
      if (!mounted) return;
      setState(() {
        _page = f.value;
        _offline = false;
      });
      unawaited(app.addRecentSearch(q));
    } catch (_) {
      if (!mounted) return;
      // spec R4: offline searches the names of cached bookmarks
      final ql = q.toLowerCase();
      setState(() {
        _offline = true;
        _offlineHits = app.bookmarks.where((b) => b.name.toLowerCase().contains(ql)).map((b) => '${b.contentId}|${b.name}').toList();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    final page = _page;
    final classes = <String, String>{};
    for (final it in page?.items ?? const <Item>[]) {
      classes[it.classIdentifier] = it.className;
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(Tokens.space16),
        child: TextField(
          controller: _q,
          autofocus: widget.initialQuery == null,
          textInputAction: TextInputAction.search,
          onChanged: _changed,
          onSubmitted: (_) => _run(),
          decoration: InputDecoration(
            hintText: l.searchHint,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _q.text.isEmpty
                ? null
                : IconButton(
                    tooltip: l.actionClose,
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _q.clear();
                      setState(() => _page = null);
                    }),
          ),
        ),
      ),
      if (classes.length > 1 || _class != null)
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Tokens.space16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: Tokens.space8),
                child: ChoiceChip(
                  label: Text(l.searchAllClasses),
                  selected: _class == null,
                  onSelected: (_) {
                    setState(() => _class = null);
                    _run();
                  },
                ),
              ),
              for (final e in classes.entries)
                Padding(
                  padding: const EdgeInsets.only(right: Tokens.space8),
                  child: ChoiceChip(
                    label: Text(e.value),
                    selected: _class == e.key,
                    onSelected: (_) {
                      setState(() => _class = e.key);
                      _run();
                    },
                  ),
                ),
            ],
          ),
        ),
      if (_loading) const LinearProgressIndicator(),
      Expanded(child: _results(context, l, app, page)),
    ]);
  }

  Widget _results(BuildContext context, dynamic l, AppState app, ItemPage? page) {
    if (_offline) {
      return ListView(children: [
        const OfflineBanner(),
        Padding(padding: const EdgeInsets.all(Tokens.space16), child: Text(context.l10n.searchOfflineNote)),
        for (final h in _offlineHits)
          ListTile(
            title: Text(h.split('|').skip(1).join('|')),
            onTap: () => context.push('/content/${h.split('|').first}'),
          ),
      ]);
    }
    if (page == null) {
      final recent = app.recentSearches;
      if (recent.isEmpty) return const SizedBox.shrink();
      return ListView(children: [
        ListTile(
          title: Text(context.l10n.searchRecent, style: Theme.of(context).textTheme.titleSmall),
          trailing: TextButton(
            onPressed: () async {
              await app.clearRecentSearches();
              setState(() {});
            },
            child: Text(context.l10n.searchClearRecent),
          ),
        ),
        for (final r in recent)
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(r),
            onTap: () {
              _q.text = r;
              _run();
            },
          ),
      ]);
    }
    if (page.items.isEmpty) return EmptyView(text: context.l10n.emptySearch(_q.text.trim()), icon: Icons.search_off);
    return Semantics(
      liveRegion: true,
      child: ListView.separated(
        itemCount: page.items.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final it = page.items[i];
          return ItemTile(item: it, onTap: () => context.push('/location/${it.locationId}'));
        },
      ),
    );
  }
}

/// R5 Saved: bookmarks and offline items.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});
  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    final bm = app.bookmarks;
    final pinned = app.pinned;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(Tokens.space16),
        child: SegmentedButton<int>(
          segments: [
            ButtonSegment(value: 0, label: Text(l.savedBookmarks), icon: const Icon(Icons.bookmark_border)),
            ButtonSegment(value: 1, label: Text(l.savedOffline), icon: const Icon(Icons.offline_pin_outlined)),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
      ),
      Expanded(
        child: _tab == 0
            ? (bm.isEmpty
                ? EmptyView(text: l.emptyBookmarks, icon: Icons.bookmark_border)
                : ListView.separated(
                    itemCount: bm.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final b = bm[i];
                      return Dismissible(
                        key: ValueKey('bm${b.contentId}'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          color: Theme.of(context).colorScheme.error,
                          alignment: AlignmentDirectional.centerEnd,
                          padding: const EdgeInsets.symmetric(horizontal: Tokens.space24),
                          child: Icon(Icons.delete, color: Theme.of(context).colorScheme.onError),
                        ),
                        onDismissed: (_) async {
                          final list = app.bookmarks.where((x) => x.contentId != b.contentId).toList();
                          await app.local.setBookmarks(app.site!.id, list);
                          setState(() {});
                        },
                        child: ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(Tokens.radiusSm),
                            child: SizedBox(width: 48, height: 48, child: NetImage(b.thumbnail)),
                          ),
                          title: Text(b.name),
                          subtitle: Text('${b.className} · ${formatDate(context, b.addedAt)}'),
                          onTap: () => context.push(b.locationId != null ? '/location/${b.locationId}' : '/content/${b.contentId}'),
                          trailing: IconButton(
                            tooltip: l.actionRemoveBookmark,
                            icon: const Icon(Icons.bookmark_remove_outlined),
                            onPressed: () async {
                              final list = app.bookmarks.where((x) => x.contentId != b.contentId).toList();
                              await app.local.setBookmarks(app.site!.id, list);
                              setState(() {});
                            },
                          ),
                        ),
                      );
                    },
                  ))
            : (pinned.isEmpty
                ? EmptyView(text: l.emptyOffline, icon: Icons.offline_pin_outlined)
                : ListView(children: [
                    for (final id in pinned)
                      ListTile(
                        leading: const Icon(Icons.offline_pin),
                        title: Text(bm.where((b) => '${b.contentId}' == id).firstOrNull?.name ?? '#$id'),
                        onTap: () => context.push('/content/$id'),
                      ),
                  ])),
      ),
    ]);
  }
}
