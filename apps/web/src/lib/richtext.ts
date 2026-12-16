// SPDX-License-Identifier: GPL-2.0-or-later
// Rich text (spec section 10): the html form, sanitized, with the supported tags; links to the same site become
// routes of the app, other links open outside it.
import DOMPurify from 'dompurify';

const ALLOWED_TAGS = [
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'strong', 'b', 'em', 'i', 'u', 's', 'a', 'ul', 'ol', 'li', 'blockquote', 'pre', 'code',
  'table', 'thead', 'tbody', 'tfoot', 'tr', 'th', 'td', 'caption', 'img', 'figure', 'figcaption', 'hr', 'br', 'sub', 'sup', 'span', 'div',
  'video', 'audio', 'source',
];
const ALLOWED_ATTR = ['href', 'src', 'srcset', 'sizes', 'alt', 'title', 'colspan', 'rowspan', 'scope', 'width', 'height', 'controls', 'poster', 'type', 'lang', 'dir', 'start', 'reversed'];

/** The in-app route of an address on the site, or null when the address is not on the site. */
export function inAppRoute(href: string, siteOrigins: string[], base: string): string | null {
  let url: URL;
  try {
    url = new URL(href, base);
  } catch {
    return null;
  }
  if (!/^https?:$/.test(url.protocol)) return null;
  const origin = siteOrigins.find((o) => url.href === o || url.href.startsWith(`${o}/`));
  if (!origin) return null;
  const path = url.href.slice(origin.length).split(/[?#]/)[0]!.replace(/^\/+|\/+$/g, '');
  // files of the storage and other non-content addresses stay outside the app
  if (/^(var|extension|design|share|content\/(image|download|view)|api)\//.test(path)) return null;
  if (!path) return '/';
  return `/path/${path.split('/').map(encodeURIComponent).join('/')}`;
}

export interface PreparedRichText {
  html: string;
  /** href -> route for links that stay in the app */
  routes: Map<string, string>;
}

export function prepareRichText(raw: string, siteOrigins: string[], base: string): PreparedRichText {
  const fragment = DOMPurify.sanitize(raw, { ALLOWED_TAGS, ALLOWED_ATTR, RETURN_DOM_FRAGMENT: true, ALLOW_DATA_ATTR: false }) ?? document.createDocumentFragment();
  const routes = new Map<string, string>();
  // empty anchors the kernel writes for its table of contents (<a name="eztoc..."></a>)
  fragment.querySelectorAll('a:not([href])').forEach((a) => {
    if (!a.textContent?.trim()) a.remove();
  });
  fragment.querySelectorAll('a[href]').forEach((a) => {
    const href = a.getAttribute('href') ?? '';
    const route = inAppRoute(href, siteOrigins, base);
    if (route) {
      routes.set(href, route);
      a.setAttribute('data-route', route);
      a.removeAttribute('target');
    } else if (/^https?:/i.test(href)) {
      a.setAttribute('target', '_blank');
      a.setAttribute('rel', 'noopener noreferrer');
    }
  });
  fragment.querySelectorAll('img').forEach((img) => {
    img.setAttribute('loading', 'lazy');
    img.setAttribute('decoding', 'async');
    if (!img.hasAttribute('alt')) img.setAttribute('alt', '');
    const src = img.getAttribute('src');
    if (src && !/^(https?:|data:)/i.test(src)) img.setAttribute('src', new URL(src, base).toString());
  });
  fragment.querySelectorAll('table').forEach((table) => {
    const wrap = document.createElement('div');
    wrap.className = 'table-scroll';
    wrap.setAttribute('role', 'region');
    wrap.setAttribute('tabindex', '0');
    table.replaceWith(wrap);
    wrap.appendChild(table);
  });
  const holder = document.createElement('div');
  holder.appendChild(fragment);
  return { html: holder.innerHTML, routes };
}
