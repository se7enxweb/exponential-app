// SPDX-License-Identifier: GPL-2.0-or-later

/// The absolute address of an image as a site gives it, or null when there is none.
///
/// Rich text carries image sources relative to the site (`/var/site/storage/images/...`) and some
/// answers use protocol-relative addresses (`//host/...`); both are resolved against [base], the
/// site's base URL. An `http:` address is upgraded when the site is served over `https:`, because a page
/// served over HTTPS (the web build) does not load mixed content. `data:` and `blob:` sources are
/// kept as they are.
String? resolveImageUrl(String? src, {String? base}) {
  final s = src?.trim();
  if (s == null || s.isEmpty) return null;
  if (s.startsWith('data:') || s.startsWith('blob:')) return s;
  final b = base == null || base.trim().isEmpty ? null : Uri.tryParse(base.trim());
  var u = Uri.tryParse(s);
  if (u == null) return null;
  if (!u.hasScheme) {
    if (s.startsWith('//')) {
      u = u.replace(scheme: b?.scheme.isNotEmpty == true ? b!.scheme : 'https');
    } else if (b != null && b.hasScheme) {
      u = b.resolveUri(u);
    } else {
      return s;
    }
  }
  if (u.scheme == 'http' && b != null && b.scheme == 'https') {
    u = u.replace(scheme: 'https');
  }
  return u.toString();
}
