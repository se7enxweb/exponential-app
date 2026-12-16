// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/build_info.dart';
import '../../design/theme.dart';
import '../../widgets/common.dart';

/// S2 About (spec section 4): program, version, copyright, license, credits, support, extending, building, links.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    final c = app.config;
    final b = app.buildInfo;
    final t = Theme.of(context);

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(0, Tokens.space24, 0, Tokens.space8),
          child: Semantics(header: true, child: Text(text, style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.primary))),
        );
    Widget row(String k, String v) => MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Tokens.space4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 160, child: Text(k, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant))),
              Expanded(child: SelectableText(v, style: t.textTheme.bodyMedium)),
            ]),
          ),
        );
    Widget link(IconData icon, String label, String? url) {
      if (url == null || url.isEmpty) return const SizedBox.shrink();
      return Semantics(
        link: true,
        hint: l.aboutOpenLink,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(label),
          subtitle: Text(url),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        ),
      );
    }

    final release = b.tag ?? l.aboutDevelopmentBuild;
    final versionText = [
      '${c.name} ${b.version}',
      '${l.aboutBranchVersion}: ${b.branchVersion}',
      '${l.aboutReleaseVersion}: $release',
      '${b.isRelease ? l.aboutReleaseDate : l.aboutBuildDate}: ${b.released}',
    ].join('\n');
    final source = c.sourceUrl ?? 'https://github.com/se7enxweb/exponential-app';

    return Scaffold(
      appBar: AppBar(title: Text(l.aboutTitle)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(Tokens.space16),
        child: ReadingColumn(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // 1. Program
            Row(children: [
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Tokens.radiusMd),
                  child: Image.asset('assets/brand/app-icon.png', width: 72, height: 72),
                ),
              ),
              const SizedBox(width: Tokens.space16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Semantics(header: true, child: Text(c.name, style: t.textTheme.headlineMedium)),
                  Text(l.aboutBuiltOn, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ]),
              ),
            ]),
            // 2. Version
            heading(l.aboutVersionHeading),
            Semantics(
              label: versionText,
              excludeSemantics: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                row(l.aboutVersionNumber, b.version),
                row(l.aboutBranchVersion, b.branchVersion),
                row(l.aboutReleaseVersion, release),
                row(b.isRelease ? l.aboutReleaseDate : l.aboutBuildDate, b.released),
              ]),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: versionText));
                  if (context.mounted) showSnack(context, l.aboutCopied);
                },
                icon: const Icon(Icons.copy, size: 18),
                label: Text(l.aboutCopyVersion),
              ),
            ),
            // 3. Documentation (owner 2026-12-16: directly under the version block, doc.exponential.earth first)
            heading(l.aboutDocumentation),
            if (c.docsUrl != null && c.docsUrl!.isNotEmpty)
              Semantics(
                link: true,
                hint: l.aboutOpenLink,
                child: Card(
                  color: t.colorScheme.primaryContainer.withValues(alpha: 0.35),
                  child: ListTile(
                    key: const ValueKey('about-docs-main'),
                    leading: Icon(Icons.menu_book, color: t.colorScheme.primary),
                    title: Text(l.aboutDocsMain, style: t.textTheme.titleMedium),
                    subtitle: Text(c.docsUrl!),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => launchUrl(Uri.parse(c.docsUrl!), mode: LaunchMode.externalApplication),
                  ),
                ),
              ),
            link(Icons.description_outlined, l.aboutHeadlessGuide, c.headlessGuideUrl),
            link(Icons.key_outlined, l.aboutOauthGuide, c.oauthGuideUrl),
            link(Icons.menu_book_outlined, l.aboutEzpedia, c.wikiUrl),
            link(Icons.public, 'exponential.earth', c.websiteUrl),
            // 4. Try it online
            heading(l.aboutTryOnline),
            link(Icons.phone_android, l.aboutFlutterWeb, c.flutterWebUrl),
            link(Icons.web, l.aboutWebApp, c.webAppUrl),
            link(Icons.info_outline, l.aboutWebAppAbout, c.webAppAboutUrl),
            // 5. Copyright
            heading(l.aboutCopyright),
            SelectableText(copyrightLine(c.copyrightStartYear, b.year, c.copyrightHolder)),
            // 6. License
            heading(l.aboutLicense),
            Text(l.aboutLicenseName, style: t.textTheme.titleSmall),
            const SizedBox(height: Tokens.space8),
            Text(l.aboutLicenseSummary),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LicenseTextScreen())),
                icon: const Icon(Icons.gavel_outlined, size: 18),
                label: Text(l.aboutLicenseRead),
              ),
            ),
            // 7. Credits
            heading(l.aboutCredits),
            Text(l.aboutCreditsBody),
            if (b.contributors.isNotEmpty) ...[
              const SizedBox(height: Tokens.space8),
              Text(l.aboutContributors, style: t.textTheme.titleSmall),
              Text(b.contributors.join(', ')),
            ],
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => showLicensePage(context: context, applicationName: c.name, applicationVersion: b.version),
                icon: const Icon(Icons.inventory_2_outlined, size: 18),
                label: Text(l.aboutComponents),
              ),
            ),
            // 8. Support
            heading(l.aboutSupport),
            link(Icons.forum_outlined, l.aboutForum, c.forumUrl),
            link(Icons.menu_book_outlined, l.aboutWiki, c.wikiUrl),
            link(Icons.bug_report_outlined, l.aboutIssues, c.issuesUrl),
            link(Icons.business_center_outlined, l.aboutCommercial, c.commercialUrl),
            // 9. Extending
            heading(l.aboutExtending),
            Text(l.aboutExtendingBody),
            // 10. Build your own
            heading(l.aboutBuildOwn),
            SelectableText(l.aboutBuildOwnBody, style: t.textTheme.bodyMedium?.copyWith(height: 1.6)),
            link(Icons.code, l.aboutSourceCode, source),
            link(Icons.checklist, l.aboutStoreChecklist, '$source/blob/main/store/OWNER-CHECKLIST.md'),
            // 11. Links
            heading(l.aboutLinks),
            link(Icons.public, l.aboutWebsite, c.websiteUrl),
            link(Icons.library_books_outlined, l.aboutDocs, c.docsUrl),
            const SizedBox(height: Tokens.space48),
          ]),
        ),
      ),
    );
  }
}

/// The full GPL text, bundled with the app.
class LicenseTextScreen extends StatelessWidget {
  const LicenseTextScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.aboutLicense)),
      body: FutureBuilder<String>(
        future: DefaultAssetBundle.of(context).loadString('assets/legal/LICENSE.txt'),
        builder: (context, snap) {
          if (!snap.hasData) return const LoadingView();
          return Scrollbar(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Tokens.space16),
              child: ReadingColumn(
                child: SelectableText(snap.data!, style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.45)),
              ),
            ),
          );
        },
      ),
    );
  }
}
