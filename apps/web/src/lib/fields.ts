// SPDX-License-Identifier: GPL-2.0-or-later
// Field values of the core contract are typed by the class, which an anonymous reader may not be allowed to read
// (rest.ini SchemaAccess). The reader recognizes each value by its shape, which the contract fixes for every
// datatype (Image, RichText, Link, ContentReference ...), so no field is guessed from its name.
import type {
  BinaryFile, Content, ContentReference, EnhancedLink, GeoLocation, Image, Link, Matrix, Metadata, Price, Rating, RichText, SelectionOption,
} from '@exponentialcms/client-typescript';

type Obj = Record<string, unknown>;
const isObj = (v: unknown): v is Obj => typeof v === 'object' && v !== null && !Array.isArray(v);
const has = (v: Obj, ...keys: string[]) => keys.every((k) => k in v);

export const isImage = (v: unknown): v is Image => isObj(v) && has(v, 'url', 'variations', 'width', 'height');
export const isRichText = (v: unknown): v is RichText => isObj(v) && has(v, 'html', 'text');
export const isReference = (v: unknown): v is ContentReference => isObj(v) && has(v, 'id', 'classIdentifier', 'name', 'href');
export const isFile = (v: unknown): v is BinaryFile => isObj(v) && has(v, 'fileName', 'mimeType', 'size', 'url');
export const isEnhancedLink = (v: unknown): v is EnhancedLink => isObj(v) && has(v, 'type', 'url', 'label', 'reference');
export const isLink = (v: unknown): v is Link => isObj(v) && has(v, 'url', 'text') && Object.keys(v).length <= 3;
export const isMetadata = (v: unknown): v is Metadata => isObj(v) && has(v, 'title', 'description', 'keywords', 'sitemapUse');
export const isGeo = (v: unknown): v is GeoLocation => isObj(v) && has(v, 'latitude', 'longitude', 'address');
export const isMatrix = (v: unknown): v is Matrix => isObj(v) && has(v, 'columns', 'rows');
export const isPrice = (v: unknown): v is Price => isObj(v) && has(v, 'price', 'incVat', 'exVat');
export const isRating = (v: unknown): v is Rating => isObj(v) && has(v, 'average', 'count');
export const isSelection = (v: unknown): v is SelectionOption => isObj(v) && has(v, 'id', 'name') && Object.keys(v).length === 2;
/** a tag of an eztags field, as Exponential 6.0.15 answers it in <field>_tags */
export const isTag = (v: unknown): v is { id: number; keyword: string } => isObj(v) && has(v, 'id', 'keyword', 'parentId', 'pathString') && typeof v['keyword'] === 'string';
export const isAuthor = (v: unknown): v is { name: string | null; email?: string | null } => isObj(v) && 'name' in v && Object.keys(v).length <= 3 && !('id' in v);

export type FieldKind =
  | 'empty' | 'text' | 'number' | 'boolean' | 'date' | 'richtext' | 'image' | 'reference' | 'references' | 'file' | 'link' | 'enhancedlink'
  | 'metadata' | 'geo' | 'matrix' | 'price' | 'rating' | 'selection' | 'authors' | 'tags' | 'taglist' | 'list' | 'object';

const ISO_DATE = /^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}(:\d{2})?([+-]\d{2}:\d{2}|Z)?)?$/;
/** the stored string of an eztags field: ids|#keywords|#parent ids|#locales */
const EZTAGS = /^\d+(\|#\d+)*\|#.+\|#\d+(\|#\d+)*\|#[a-z]{3}-[A-Z]{2}(\|#[a-z]{3}-[A-Z]{2})*$/;

export function fieldKind(value: unknown): FieldKind {
  if (value === null || value === undefined || value === '') return 'empty';
  if (typeof value === 'boolean') return 'boolean';
  if (typeof value === 'number') return 'number';
  if (typeof value === 'string') {
    if (EZTAGS.test(value)) return 'tags';
    if (ISO_DATE.test(value)) return 'date';
    return 'text';
  }
  if (Array.isArray(value)) {
    if (value.length === 0) return 'empty';
    if (value.every(isReference)) return 'references';
    if (value.every(isTag)) return 'taglist';
    if (value.every(isSelection)) return 'selection';
    if (value.every(isAuthor)) return 'authors';
    return 'list';
  }
  if (isRichText(value)) return (value.html ?? '').trim() || (value.text ?? '').trim() ? 'richtext' : 'empty';
  if (isImage(value)) return value.url ? 'image' : 'empty';
  if (isReference(value)) return 'reference';
  if (isFile(value)) return value.url ? 'file' : 'empty';
  if (isEnhancedLink(value)) return value.url ? 'enhancedlink' : 'empty';
  if (isMetadata(value)) return 'metadata';
  if (isLink(value)) return value.url ? 'link' : 'empty';
  if (isGeo(value)) return value.latitude !== null && value.longitude !== null ? 'geo' : 'empty';
  if (isMatrix(value)) return value.rows.length ? 'matrix' : 'empty';
  if (isPrice(value)) return 'price';
  if (isRating(value)) return value.count > 0 ? 'rating' : 'empty';
  return 'object';
}

/** The keywords of an eztags stored string (ids|#keywords|#parent ids|#locales). */
export function parseTags(stored: string): string[] {
  const parts = stored.split('|#');
  const n = parts.findIndex((p) => !/^\d+$/.test(p));
  if (n <= 0) return [];
  return parts.slice(n, n * 2);
}

/** "teaser_intro" -> "Teaser intro": the label of a field when the class contract cannot be read. */
export function humanize(identifier: string): string {
  const words = identifier.replace(/[_-]+/g, ' ').replace(/([a-z])([A-Z])/g, '$1 $2').trim().toLowerCase();
  return words.charAt(0).toUpperCase() + words.slice(1);
}

const TITLE_FIELDS = ['title', 'name', 'short_name', 'teaser_title', 'short_title'];
const LEAD_FIELDS = ['full_intro', 'intro', 'short_description', 'lead', 'summary', 'description'];
const TEASER_FIELDS = ['teaser_intro', 'short_description', 'full_intro', 'intro', 'description', 'summary', 'body'];
const IMAGE_FIELDS = ['image', 'teaser_image', 'main_image', 'picture', 'photo'];

/** The main image of content: a conventionally named image field, else the first image field. */
export function primaryImage(content: Pick<Content, 'fields'>, prefer: 'main' | 'teaser' = 'main'): { field: string; image: Image } | null {
  const order = prefer === 'teaser' ? ['teaser_image', ...IMAGE_FIELDS] : IMAGE_FIELDS;
  for (const name of order) {
    const v = content.fields[name];
    if (isImage(v) && v.url) return { field: name, image: v };
  }
  for (const [name, v] of Object.entries(content.fields)) if (isImage(v) && v.url) return { field: name, image: v };
  return null;
}

export function teaserText(content: Pick<Content, 'fields'>, max = 220): string | null {
  for (const name of TEASER_FIELDS) {
    const v = content.fields[name];
    const text = isRichText(v) ? v.text : typeof v === 'string' && name !== 'body' ? v : null;
    if (text && text.trim()) {
      const clean = text.replace(/\s+/g, ' ').trim();
      return clean.length > max ? `${clean.slice(0, max).replace(/\s+\S*$/, '')}…` : clean;
    }
  }
  return null;
}

export interface ArticleParts {
  lead: { field: string; value: RichText } | null;
  image: { field: string; image: Image } | null;
  metadata: Metadata | null;
  /** fields in contract order, without the title, the lead, the hero image, empty ones and metadata */
  rest: [string, unknown][];
}

export function articleParts(content: Content): ArticleParts {
  const image = primaryImage(content, 'main');
  let lead: ArticleParts['lead'] = null;
  for (const name of LEAD_FIELDS) {
    const v = content.fields[name];
    if (isRichText(v) && fieldKind(v) === 'richtext') {
      lead = { field: name, value: v };
      break;
    }
  }
  let metadata: Metadata | null = null;
  const titleValue = (v: unknown) => typeof v === 'string' && v.trim() === content.name.trim();
  const rest: [string, unknown][] = [];
  for (const [name, value] of Object.entries(content.fields)) {
    const kind = fieldKind(value);
    if (kind === 'metadata') {
      metadata = value as Metadata;
      continue;
    }
    if (kind === 'empty') continue;
    if (name === lead?.field || name === image?.field) continue;
    if (TITLE_FIELDS.includes(name) && (titleValue(value) || name === 'teaser_title' || name === 'short_name')) continue;
    if (name === 'teaser_image' || name === 'teaser_intro' || name === 'css_class' || name === 'url_text') continue;
    rest.push([name, value]);
  }
  return { lead, image, metadata, rest };
}

/** srcset of an image from its aliases (widths the server reports) and the original. */
export function srcSet(image: Image): string {
  const entries = new Map<number, string>();
  for (const v of image.variations) if (v.url && v.width) entries.set(v.width, v.url);
  if (image.url && image.width) entries.set(image.width, image.url);
  return [...entries.entries()].sort((a, b) => a[0] - b[0]).map(([w, url]) => `${url} ${w}w`).join(', ');
}

/** The best single address for a display width (CSS pixels times density). */
export function bestImageUrl(image: Image, width: number): string | null {
  const candidates = [...image.variations.filter((v) => v.url && v.width), ...(image.url && image.width ? [{ url: image.url, width: image.width }] : [])] as { url: string; width: number }[];
  if (!candidates.length) return image.url;
  candidates.sort((a, b) => a.width - b.width);
  return (candidates.find((c) => c.width >= width) ?? candidates[candidates.length - 1]!).url;
}
