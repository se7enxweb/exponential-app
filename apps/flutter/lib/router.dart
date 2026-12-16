// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/app_state.dart';
import 'design/theme.dart';
import 'features/admin/admin_screens.dart';
import 'features/editor/edit_screen.dart';
import 'features/editor/editor_screens.dart';
import 'features/reader/reader_screens.dart';
import 'features/settings/about_screen.dart';
import 'features/settings/add_site_screen.dart';
import 'features/settings/settings_screens.dart';
import 'widgets/common.dart';

class _Dest {
  const _Dest(this.path, this.icon, this.selectedIcon, this.label);
  final String path;
  final IconData icon;
  final IconData selectedIcon;
  final String Function(BuildContext) label;
}

List<_Dest> _destinations(AppMode mode) {
  switch (mode) {
    case AppMode.reader:
      return [
        _Dest('/', Icons.home_outlined, Icons.home, (c) => c.l10n.navHome),
        _Dest('/browse', Icons.account_tree_outlined, Icons.account_tree, (c) => c.l10n.navBrowse),
        _Dest('/search', Icons.search, Icons.search, (c) => c.l10n.navSearch),
        _Dest('/saved', Icons.bookmarks_outlined, Icons.bookmarks, (c) => c.l10n.navSaved),
        _Dest('/settings', Icons.settings_outlined, Icons.settings, (c) => c.l10n.navSettings),
      ];
    case AppMode.editor:
      return [
        _Dest('/edit/drafts', Icons.edit_note_outlined, Icons.edit_note, (c) => c.l10n.navDrafts),
        _Dest('/edit/new', Icons.add_box_outlined, Icons.add_box, (c) => c.l10n.navCreate),
        _Dest('/edit/media', Icons.add_photo_alternate_outlined, Icons.add_photo_alternate, (c) => c.l10n.navMedia),
        _Dest('/browse', Icons.account_tree_outlined, Icons.account_tree, (c) => c.l10n.navBrowse),
        _Dest('/settings', Icons.settings_outlined, Icons.settings, (c) => c.l10n.navSettings),
      ];
    case AppMode.admin:
      return [
        _Dest('/admin', Icons.dashboard_outlined, Icons.dashboard, (c) => c.l10n.navDashboard),
        _Dest('/admin/approvals', Icons.fact_check_outlined, Icons.fact_check, (c) => c.l10n.navApprovals),
        _Dest('/admin/notifications', Icons.notifications_none, Icons.notifications, (c) => c.l10n.navNotifications),
        _Dest('/admin/users', Icons.group_outlined, Icons.group, (c) => c.l10n.navUsers),
        _Dest('/admin/cache', Icons.cached_outlined, Icons.cached, (c) => c.l10n.navCache),
        _Dest('/admin/system', Icons.monitor_heart_outlined, Icons.monitor_heart, (c) => c.l10n.navSystem),
      ];
  }
}

String _modeLabel(BuildContext c, AppMode m) => switch (m) {
      AppMode.reader => c.l10n.modeReader,
      AppMode.editor => c.l10n.modeEditor,
      AppMode.admin => c.l10n.modeAdmin,
    };

String _modeHome(AppMode m) => switch (m) {
      AppMode.reader => '/',
      AppMode.editor => '/edit/drafts',
      AppMode.admin => '/admin',
    };

/// The adaptive shell: bottom navigation on compact, a rail on medium and expanded windows (spec 3.2).
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final l = context.l10n;
    final width = MediaQuery.sizeOf(context).width;
    final dests = _destinations(app.mode);
    final compact = width < Tokens.breakpointMedium;
    final visible = compact && dests.length > 5 ? dests.take(5).toList() : dests;
    var index = -1;
    var best = -1;
    for (var i = 0; i < visible.length; i++) {
      final p = visible[i].path;
      final match = p == '/' ? location == '/' : (location == p || location.startsWith('$p/') || location.startsWith('$p?'));
      if (match && p.length > best) {
        best = p.length;
        index = i;
      }
    }
    final modes = app.availableModes;
    void goMode(AppMode m) {
      app.setMode(m);
      context.go(_modeHome(m));
    }

    final siteButton = Tooltip(
      message: l.siteSwitch,
      child: InkWell(
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
        onTap: () => _sitesSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.space8, vertical: Tokens.space8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            ExcludeSemantics(
              child: Image.asset('assets/brand/app-icon.png', width: 28, height: 28, semanticLabel: app.config.name),
            ),
            const SizedBox(width: Tokens.space8),
            Flexible(
              child: Text(app.site?.name ?? app.config.name, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
            ),
            const Icon(Icons.expand_more, size: 18),
          ]),
        ),
      ),
    );

    final modeSwitch = modes.length < 2
        ? null
        : SegmentedButton<AppMode>(
            showSelectedIcon: false,
            segments: [for (final m in modes) ButtonSegment(value: m, label: Text(_modeLabel(context, m)))],
            selected: {app.mode},
            onSelectionChanged: (s) => goMode(s.first),
          );

    final appBar = AppBar(
      titleSpacing: Tokens.space8,
      title: siteButton,
      actions: [
        if (!compact && modeSwitch != null) Padding(padding: const EdgeInsets.only(right: Tokens.space8), child: modeSwitch),
        if (!app.signedIn && (app.config.editorMode || app.config.adminMode))
          TextButton(onPressed: () => showSignIn(context), child: Text(l.actionSignIn)),
        PopupMenuButton<String>(
          key: const ValueKey('app-help-menu'),
          tooltip: l.menuHelp,
          icon: const Icon(Icons.help_outline),
          onSelected: (v) {
            if (v == 'docs' && app.config.docsUrl != null) {
              launchUrl(Uri.parse(app.config.docsUrl!), mode: LaunchMode.externalApplication);
            } else if (v == 'about') {
              context.push('/about');
            }
          },
          itemBuilder: (_) => [
            if (app.config.docsUrl != null && app.config.docsUrl!.isNotEmpty)
              PopupMenuItem(value: 'docs', child: Text(l.menuDocumentation(app.config.name))),
            PopupMenuItem(value: 'about', child: Text(l.aboutTitle)),
          ],
        ),
      ],
      bottom: compact && modeSwitch != null
          ? PreferredSize(
              preferredSize: const Size.fromHeight(56),
              child: Padding(padding: const EdgeInsets.only(bottom: Tokens.space8), child: modeSwitch),
            )
          : null,
    );

    if (compact) {
      return Scaffold(
        appBar: appBar,
        body: child,
        bottomNavigationBar: NavigationBar(
          selectedIndex: index < 0 ? 0 : index,
          onDestinationSelected: (i) => context.go(visible[i].path),
          destinations: [
            for (final d in visible) NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label(context)),
          ],
        ),
      );
    }
    final extended = width >= Tokens.breakpointExpanded;
    return Scaffold(
      appBar: appBar,
      body: Row(children: [
        NavigationRail(
          extended: extended,
          labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          selectedIndex: index < 0 ? null : index,
          onDestinationSelected: (i) => context.go(visible[i].path),
          destinations: [
            for (final d in visible)
              NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label(context))),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: child),
      ]),
    );
  }
}

void _sitesSheet(BuildContext context) {
  final app = AppScope.read(context);
  final l = context.l10n;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        ListTile(title: Text(l.sitesTitle, style: Theme.of(c).textTheme.titleMedium)),
        for (final s in app.sites)
          ListTile(
            leading: Icon(s.id == app.site?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked),
            title: Text(s.name),
            subtitle: Text(s.host),
            onTap: () {
              Navigator.pop(c);
              app.selectSite(s.id);
              context.go('/');
            },
          ),
        if (app.config.allowUserSites)
          ListTile(
            leading: const Icon(Icons.add),
            title: Text(l.actionAddSite),
            onTap: () {
              Navigator.pop(c);
              showAddSite(context);
            },
          ),
      ]),
    ),
  );
}

class NoSiteScreen extends StatelessWidget {
  const NoSiteScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: EmptyView(
          text: context.l10n.noSites,
          icon: Icons.public,
          action: FilledButton.icon(onPressed: () => showAddSite(context), icon: const Icon(Icons.add), label: Text(context.l10n.actionAddSite)),
        ),
      );
}

int? _int(String? s) => s == null ? null : int.tryParse(s);

/// Routes of spec 3.3.
GoRouter buildRouter(AppState app) {
  return GoRouter(
    refreshListenable: app,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      if (loc == '/add-site' || loc == '/about') return null;
      if (app.site == null && loc != '/welcome') return '/welcome';
      if (app.site != null && loc == '/welcome') return '/';
      if ((loc.startsWith('/edit') && !app.caps.canEdit) || (loc.startsWith('/admin') && !app.caps.canAdmin)) {
        if (app.caps.loaded) return '/';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/welcome', builder: (_, __) => const NoSiteScreen()),
      GoRoute(path: '/about', builder: (_, __) => const AboutScreen()),
      GoRoute(
        path: '/signin',
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: Text(context.l10n.actionSignIn)),
          body: SafeArea(child: SingleChildScrollView(child: SignInPanel(onDone: () => context.go('/')))),
        ),
      ),
      GoRoute(path: '/add-site', builder: (_, s) => AddSiteScreen(url: s.uri.queryParameters['url'] ?? '')),
      GoRoute(path: '/oauth/callback', redirect: (_, __) => '/'),
      GoRoute(path: '/content/:id', builder: (_, s) => ContentScreen(contentId: _int(s.pathParameters['id']))),
      GoRoute(path: '/location/:id', builder: (_, s) => ContentScreen(locationId: _int(s.pathParameters['id']))),
      GoRoute(path: '/path/:rest(.*)', builder: (_, s) => ContentScreen(urlPath: '/${s.pathParameters['rest'] ?? ''}')),
      GoRoute(path: '/s/:site', redirect: (_, s) {
        app.selectSite(s.pathParameters['site']!);
        return '/';
      }),
      GoRoute(
        path: '/edit/new/form',
        builder: (_, s) => EditScreen(
          parentId: _int(s.uri.queryParameters['parent']),
          classIdentifier: s.uri.queryParameters['class'],
          language: s.uri.queryParameters['language'],
        ),
      ),
      GoRoute(
        path: '/edit/draft/:key',
        builder: (_, s) {
          final key = Uri.decodeComponent(s.pathParameters['key']!);
          final d = app.drafts.where((x) => x.key == key).firstOrNull;
          return EditScreen(
            contentId: d?.contentId,
            version: d?.version ?? 0,
            parentId: d?.parentId,
            classIdentifier: d?.classIdentifier,
            language: d?.language,
            draftKey: key,
          );
        },
      ),
      GoRoute(path: '/edit/:id/versions', builder: (_, s) => VersionsScreen(contentId: _int(s.pathParameters['id'])!)),
      GoRoute(path: '/edit/:id/locations', builder: (_, s) => LocationsScreen(contentId: _int(s.pathParameters['id'])!)),
      GoRoute(path: '/edit/:id/translations', builder: (_, s) => TranslationsScreen(contentId: _int(s.pathParameters['id'])!)),
      GoRoute(
        path: '/edit/:id/:version',
        redirect: (_, s) => _int(s.pathParameters['id']) == null ? '/edit/drafts' : null,
        builder: (_, s) => EditScreen(
          contentId: _int(s.pathParameters['id']),
          version: _int(s.pathParameters['version']) ?? 0,
          language: s.uri.queryParameters['language'],
        ),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.uri.toString(), child: child),
        routes: [
          GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
          GoRoute(path: '/browse', builder: (_, __) => const BrowseScreen()),
          GoRoute(path: '/browse/:id', builder: (_, s) => BrowseScreen(locationId: _int(s.pathParameters['id']))),
          GoRoute(path: '/search', builder: (_, s) => SearchScreen(initialQuery: s.uri.queryParameters['q'])),
          GoRoute(path: '/saved', builder: (_, __) => const SavedScreen()),
          GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
          GoRoute(path: '/edit/drafts', builder: (_, __) => const DraftsScreen()),
          GoRoute(
            path: '/edit/new',
            builder: (_, s) => CreateScreen(
              parentId: _int(s.uri.queryParameters['parent']),
              classIdentifier: s.uri.queryParameters['class'],
            ),
          ),
          GoRoute(path: '/edit/media', builder: (_, __) => const MediaScreen()),
          GoRoute(path: '/admin', builder: (_, __) => const DashboardScreen()),
          GoRoute(path: '/admin/approvals', builder: (_, __) => const ApprovalsScreen()),
          GoRoute(path: '/admin/notifications', builder: (_, __) => const NotificationsScreen()),
          GoRoute(path: '/admin/users', builder: (_, __) => const UsersScreen()),
          GoRoute(path: '/admin/cache', builder: (_, __) => const CacheScreen()),
          GoRoute(path: '/admin/system', builder: (_, __) => const SystemScreen()),
        ],
      ),
    ],
  );
}
