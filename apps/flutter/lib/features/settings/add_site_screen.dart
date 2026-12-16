// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../config/app_config.dart';
import '../../core/api/errors.dart';
import '../../widgets/common.dart';

/// `/add-site?url=<site>`: the link a site's Setup > App Connect page shows. Checks the address, asks, adds it.
class AddSiteScreen extends StatefulWidget {
  const AddSiteScreen({super.key, required this.url});
  final String url;
  @override
  State<AddSiteScreen> createState() => _AddSiteScreenState();
}

class _AddSiteScreenState extends State<AddSiteScreen> {
  SiteEntry? _site;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final s = await context.app.probeSite(widget.url);
        if (mounted) setState(() => _site = s);
      } catch (e) {
        if (mounted) setState(() => _error = e);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final app = context.app;
    Widget body;
    if (!app.config.allowUserSites) {
      body = EmptyView(text: l.siteErrorNotExponential, icon: Icons.block);
    } else if (_error != null) {
      final e = _error;
      final text = e is ApiError && e.kind == ApiErrorKind.disabled
          ? l.siteErrorDisabled
          : e is ApiError && e.kind == ApiErrorKind.notFound
              ? l.siteErrorNotExponential
              : errorText(context, e!);
      body = EmptyView(text: text, icon: Icons.error_outline);
    } else if (_site == null) {
      body = const LoadingView();
    } else {
      body = EmptyView(
        text: l.siteAddFound(_site!.name),
        icon: Icons.public,
        action: FilledButton.icon(
          onPressed: () async {
            await app.addSite(_site!);
            if (context.mounted) context.go('/');
          },
          icon: const Icon(Icons.add),
          label: Text(l.actionAddSite),
        ),
      );
    }
    return Scaffold(appBar: AppBar(title: Text(l.siteAddTitle)), body: body);
  }
}
