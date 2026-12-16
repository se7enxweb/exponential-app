// SPDX-License-Identifier: GPL-2.0-or-later
// A small ICU MessageFormat subset (spec section 13): {name} placeholders, {n, plural, =0 {...} one {...} other {...}}
// with # for the number, and {x, select, a {...} other {...}}. Enough for the shared catalogs; no concatenation.

export type Params = Record<string, string | number | null | undefined>;

function findClose(text: string, open: number): number {
  let depth = 0;
  for (let i = open; i < text.length; i++) {
    if (text[i] === '{') depth++;
    else if (text[i] === '}' && --depth === 0) return i;
  }
  return -1;
}

function parseOptions(body: string): Map<string, string> {
  const options = new Map<string, string>();
  let i = 0;
  while (i < body.length) {
    while (i < body.length && /\s/.test(body[i]!)) i++;
    const start = i;
    while (i < body.length && body[i] !== '{' && !/\s/.test(body[i]!)) i++;
    const key = body.slice(start, i);
    while (i < body.length && body[i] !== '{') i++;
    const close = findClose(body, i);
    if (!key || close < 0) break;
    options.set(key, body.slice(i + 1, close));
    i = close + 1;
  }
  return options;
}

export function formatMessage(message: string, params: Params, locale: string, hash?: string): string {
  let out = '';
  let i = 0;
  while (i < message.length) {
    const ch = message[i]!;
    if (ch === '#' && hash !== undefined) {
      out += hash;
      i++;
      continue;
    }
    if (ch !== '{') {
      out += ch;
      i++;
      continue;
    }
    const close = findClose(message, i);
    if (close < 0) {
      out += message.slice(i);
      break;
    }
    const inner = message.slice(i + 1, close);
    const comma = inner.indexOf(',');
    if (comma < 0) {
      const value = params[inner.trim()];
      out += value === undefined || value === null ? '' : typeof value === 'number' ? new Intl.NumberFormat(locale).format(value) : value;
    } else {
      const name = inner.slice(0, comma).trim();
      const rest = inner.slice(comma + 1);
      const comma2 = rest.indexOf(',');
      const kind = rest.slice(0, comma2).trim();
      const options = parseOptions(rest.slice(comma2 + 1));
      const value = params[name];
      if (kind === 'plural') {
        const n = typeof value === 'number' ? value : Number(value ?? 0);
        const exact = options.get(`=${n}`);
        const branch = exact ?? options.get(new Intl.PluralRules(locale).select(n)) ?? options.get('other') ?? '';
        out += formatMessage(branch, params, locale, new Intl.NumberFormat(locale).format(n));
      } else if (kind === 'select') {
        out += formatMessage(options.get(String(value)) ?? options.get('other') ?? '', params, locale, hash);
      } else {
        out += message.slice(i, close + 1);
      }
    }
    i = close + 1;
  }
  return out;
}
