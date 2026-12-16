// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/errors.dart';
import '../../core/app_state.dart';
import '../../design/theme.dart';
import '../../widgets/common.dart';

/// S1 Settings.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int? _bytes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final b = await context.app.offlineBytes();
      if (mounted) setState(() => _bytes = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    final t = Theme.of(context);
    Widget header(String s) => Padding(
          padding: const EdgeInsets.fromLTRB(Tokens.space16, Tokens.space24, Tokens.space16, Tokens.space8),
          child: Semantics(header: true, child: Text(s, style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary))),
        );
    final s = app.auth.session;
    return ListView(children: [
      header(l.sitesTitle),
      for (final site in app.sites)
        RadioListTile<String>(
          value: site.id,
          groupValue: app.site?.id,
          onChanged: (v) => app.selectSite(v!),
          title: Text(site.name),
          subtitle: Text(site.baseUrl),
          secondary: site.fromConfig
              ? null
              : IconButton(
                  tooltip: l.actionRemove,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await confirm(context, '${l.actionRemove}: ${site.name}?')) await app.removeSite(site.id);
                  },
                ),
        ),
      if (app.config.allowUserSites)
        ListTile(leading: const Icon(Icons.add), title: Text(l.actionAddSite), onTap: () => showAddSite(context)),
      header(l.settingsAccount),
      if (app.signedIn)
        ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: Text(l.signedInAs(s.userName ?? s.login ?? '…')),
          subtitle: Text(app.site?.host ?? ''),
          trailing: TextButton(onPressed: app.signOut, child: Text(l.actionSignOut)),
        )
      else
        ListTile(
          leading: const Icon(Icons.login),
          title: Text(l.notSignedIn),
          trailing: FilledButton(onPressed: () => showSignIn(context), child: Text(l.actionSignIn)),
        ),
      header(l.settingsAppearance),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tokens.space16),
        child: SegmentedButton<ThemeMode>(
          segments: [
            ButtonSegment(value: ThemeMode.system, label: Text(l.settingsThemeSystem)),
            ButtonSegment(value: ThemeMode.light, label: Text(l.settingsThemeLight)),
            ButtonSegment(value: ThemeMode.dark, label: Text(l.settingsThemeDark)),
          ],
          selected: {app.themeMode},
          onSelectionChanged: (v) => app.setThemeMode(v.first),
        ),
      ),
      SwitchListTile(title: Text(l.settingsHighContrast), value: app.highContrast, onChanged: app.setHighContrast),
      ListTile(
        title: Text(l.settingsTextSize),
        subtitle: Slider(
          value: app.textScale,
          min: 0.85,
          max: 2.0,
          divisions: 23,
          label: '${(app.textScale * 100).round()} %',
          semanticFormatterCallback: (v) => '${(v * 100).round()} %',
          onChanged: app.setTextScale,
        ),
      ),
      header(l.settingsLanguage),
      RadioListTile<String?>(
        value: null,
        groupValue: app.locale?.languageCode,
        onChanged: (_) => app.setLocale(null),
        title: Text(l.settingsLanguageSystem),
      ),
      for (final code in app.config.locales)
        RadioListTile<String?>(
          value: code,
          groupValue: app.locale?.languageCode,
          onChanged: (v) => app.setLocale(Locale(v!)),
          title: Text(_languageName(code)),
        ),
      if (app.config.offline) ...[
        header(l.settingsOffline),
        ListTile(
          title: Text(l.settingsOfflineUsed(formatBytes(_bytes ?? 0), '${app.offlineLimitMb} MB')),
          subtitle: Slider(
            value: app.offlineLimitMb.toDouble(),
            min: 50,
            max: 2000,
            divisions: 39,
            label: '${app.offlineLimitMb} MB',
            onChanged: (v) => app.setOfflineLimit(v.round()),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.delete_sweep_outlined),
          title: Text(l.settingsOfflineClear),
          onTap: () async {
            if (!await confirm(context, '${l.settingsOfflineClear}?')) return;
            await app.clearOffline();
            final b = await app.offlineBytes();
            if (mounted) setState(() => _bytes = b);
          },
        ),
        SwitchListTile(title: Text(l.settingsDataSaver), value: app.dataSaver, onChanged: app.setDataSaver),
      ],
      header(l.settingsAbout),
      if (app.config.docsUrl != null && app.config.docsUrl!.isNotEmpty)
        ListTile(
          key: const ValueKey('settings-help-docs'),
          leading: const Icon(Icons.menu_book_outlined),
          title: Text(l.helpAndDocs),
          subtitle: Text(app.config.docsUrl!),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => launchUrl(Uri.parse(app.config.docsUrl!), mode: LaunchMode.externalApplication),
        ),
      ListTile(
        leading: const Icon(Icons.info_outline),
        title: Text(l.aboutTitle),
        subtitle: Text('${app.config.name} ${app.buildInfo.version}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push('/about'),
      ),
      ListTile(title: Text(l.settingsPrivacy)),
      const SizedBox(height: Tokens.space48),
    ]);
  }
}

String _languageName(String code) => const {'en': 'English', 'de': 'Deutsch', 'fr': 'Français', 'es': 'Español', 'it': 'Italiano'}[code] ?? code;

/// Add a site (spec 7).
Future<void> showAddSite(BuildContext context) => showDialog<void>(context: context, builder: (_) => const _AddSiteDialog());

class _AddSiteDialog extends StatefulWidget {
  const _AddSiteDialog();
  @override
  State<_AddSiteDialog> createState() => _AddSiteDialogState();
}

class _AddSiteDialogState extends State<_AddSiteDialog> {
  final _c = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final app = context.app;
    final l = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await app.probeSite(_c.text);
      if (!mounted) return;
      final ok = await confirm(context, l.siteAddFound(s.name), ok: l.actionAddSite);
      if (ok) {
        await app.addSite(s);
        if (mounted) Navigator.pop(context);
      }
    } on ApiError catch (e) {
      setState(() {
        _error = switch (e.kind) {
          ApiErrorKind.badInput => e.message == 'https' ? l.siteErrorHttps : l.errorBadInput,
          ApiErrorKind.disabled => l.siteErrorDisabled,
          ApiErrorKind.notFound => l.siteErrorNotExponential,
          _ => errorText(context, e),
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(l.siteAddTitle),
      content: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(hintText: l.siteAddHint, errorText: _error, errorMaxLines: 3),
        onSubmitted: (_) => _check(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.actionCancel)),
        FilledButton(onPressed: _busy ? null : _check, child: Text(l.siteAddCheck)),
      ],
    );
  }
}

/// Sign-in (spec 6): OAuth in the system browser, or a personal API key.
Future<void> showSignIn(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const SignInPanel(),
    );

/// The sign-in panel: the bottom sheet of every screen, and the page of the route /signin.
class SignInPanel extends StatefulWidget {
  const SignInPanel({super.key, this.onDone});

  /// Called after a sign-in instead of closing the sheet.
  final VoidCallback? onDone;
  @override
  State<SignInPanel> createState() => _SignInPanelState();
}

class _SignInPanelState extends State<SignInPanel> {
  bool _key = false;
  bool _busy = false;
  final _k = TextEditingController();

  @override
  void dispose() {
    _k.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
      if (!mounted) return;
      if (widget.onDone != null) {
        widget.onDone!();
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showError(context, e is ApiError ? e : ApiError(ApiErrorKind.unknown, message: '$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final AppState app = context.app;
    return Padding(
      padding: EdgeInsets.fromLTRB(Tokens.space24, 0, Tokens.space24, Tokens.space24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(l.signInTitle(app.site?.name ?? ''), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: Tokens.space12),
        Text(l.signInBody),
        const SizedBox(height: Tokens.space24),
        FilledButton.icon(
          onPressed: _busy ? null : () => _run(app.signIn),
          icon: const Icon(Icons.login),
          label: Text(l.actionSignIn),
        ),
        const SizedBox(height: Tokens.space8),
        TextButton(onPressed: () => setState(() => _key = !_key), child: Text(l.signInApiKey)),
        if (_key) ...[
          TextField(
            controller: _k,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(hintText: l.signInApiKeyHint),
          ),
          const SizedBox(height: Tokens.space8),
          OutlinedButton(
            onPressed: _busy ? null : () => _run(() => app.signInWithKey(_k.text)),
            child: Text(l.actionSave),
          ),
        ],
      ]),
    );
  }
}
