// SPDX-License-Identifier: GPL-2.0-or-later
// The renderer of one field (spec R3 and section 10), chosen by the shape of its value.
import { Link } from 'react-router';
import type { ContentReference, EnhancedLink, GeoLocation, Image, Matrix, Price, Rating } from '@exponentialcms/client-typescript';
import { useI18n } from '../i18n/i18n';
import { fieldKind, humanize, isRichText, parseTags, srcSet } from '../lib/fields';
import { Icon } from './Icon';
import { RichText } from './RichText';

function refRoute(ref: ContentReference) {
  return ref.mainLocationId ? `/location/${ref.mainLocationId}` : `/content/${ref.id}`;
}

function References({ items }: { items: ContentReference[] }) {
  return (
    <ul className="list">
      {items.map((ref) => (
        <li key={ref.id}>
          <Link className="list-row" to={refRoute(ref)}>
            <span className="list-thumb"><Icon name="drafts" /></span>
            <span className="list-text">
              <strong>{ref.name}</strong>
              <span>{humanize(ref.classIdentifier.replace(/^ng_/, ''))}</span>
            </span>
            <Icon name="chevron" className="list-chevron" />
          </Link>
        </li>
      ))}
    </ul>
  );
}

function ImageField({ image, label, onOpen }: { image: Image; label: string; onOpen?: () => void }) {
  const { t } = useI18n();
  const img = <img src={image.url ?? undefined} srcSet={srcSet(image)} sizes="(min-width: 760px) 720px, 100vw" alt={image.alt ?? ''} loading="lazy" decoding="async" width={image.width ?? undefined} height={image.height ?? undefined} />;
  return (
    <figure className="article-figure">
      {onOpen ? (
        <button type="button" onClick={onOpen} aria-label={t('gallery_open', { name: image.alt || label })}>
          {img}
        </button>
      ) : (
        img
      )}
      {image.alt ? <figcaption>{image.alt}</figcaption> : null}
    </figure>
  );
}

export function FieldValue({ name, value, onOpenImage }: { name: string; value: unknown; onOpenImage?: (image: Image) => void }) {
  const { t, date, number, bytes } = useI18n();
  const kind = fieldKind(value);
  switch (kind) {
    case 'richtext':
      return isRichText(value) && value.html ? <RichText html={value.html} /> : <p>{(value as { text: string }).text}</p>;
    case 'text':
      return <p className="prose" style={{ whiteSpace: 'pre-line' }}>{value as string}</p>;
    case 'number':
      return <p>{number(value as number)}</p>;
    case 'boolean':
      return <p>{value ? t('common_yes') : t('common_no')}</p>;
    case 'date':
      return <p><time dateTime={value as string}>{date(value as string, (value as string).includes('T') ? 'long' : 'medium')}</time></p>;
    case 'image': {
      const image = value as Image;
      return <ImageField image={image} label={humanize(name)} {...(onOpenImage ? { onOpen: () => onOpenImage(image) } : {})} />;
    }
    case 'reference':
      return <References items={[value as ContentReference]} />;
    case 'references':
      return <References items={value as ContentReference[]} />;
    case 'file': {
      const file = value as { url: string; fileName: string | null; size: number | null; mimeType: string | null };
      return (
        <a className="btn" href={file.url} download={file.fileName ?? true}>
          <Icon name="download" />
          {file.fileName ?? t('field_file_download')}
          {file.size ? <span className="muted"> · {bytes(file.size)}</span> : null}
        </a>
      );
    }
    case 'link': {
      const link = value as { url: string; text: string | null };
      return <p><a href={link.url} target="_blank" rel="noopener noreferrer">{link.text || link.url} <Icon name="openExternal" size={16} /></a></p>;
    }
    case 'enhancedlink': {
      const link = value as EnhancedLink;
      if (link.type === 'internal' && link.content) return <References items={[link.content]} />;
      return <p><a href={link.url!} target="_blank" rel="noopener noreferrer">{link.label || link.url} <Icon name="openExternal" size={16} /></a></p>;
    }
    case 'tags':
      return (
        <div className="chips">
          {parseTags(value as string).map((tag) => (
            <Link key={tag} className="chip" to={`/search?q=${encodeURIComponent(tag)}`}>{tag}</Link>
          ))}
        </div>
      );
    case 'taglist':
      return (
        <div className="chips">
          {(value as { id: number; keyword: string }[]).map((tag) => (
            <Link key={tag.id} className="chip" to={`/search?q=${encodeURIComponent(tag.keyword)}`}>{tag.keyword}</Link>
          ))}
        </div>
      );
    case 'selection':
      return <div className="chips">{(value as { id: number; name: string | null }[]).map((o) => <span key={o.id} className="badge">{o.name}</span>)}</div>;
    case 'authors':
      return <p>{(value as { name: string | null }[]).map((a) => a.name).filter(Boolean).join(', ')}</p>;
    case 'geo': {
      const geo = value as GeoLocation;
      const q = `${geo.latitude},${geo.longitude}`;
      return (
        <p>
          {geo.address ? <>{geo.address}<br /></> : null}
          <a href={`https://www.openstreetmap.org/?mlat=${geo.latitude}&mlon=${geo.longitude}#map=15/${q.replace(',', '/')}`} target="_blank" rel="noopener noreferrer">
            {t('field_map_open')} <Icon name="openExternal" size={16} />
          </a>
        </p>
      );
    }
    case 'matrix': {
      const m = value as Matrix;
      return (
        <div className="prose">
          <div className="table-scroll" role="region" tabIndex={0} aria-label={humanize(name)}>
            <table>
              <thead><tr>{m.columns.map((c) => <th key={c} scope="col">{c}</th>)}</tr></thead>
              <tbody>{m.rows.map((r, i) => <tr key={i}>{r.map((c, j) => <td key={j}>{c}</td>)}</tr>)}</tbody>
            </table>
          </div>
        </div>
      );
    }
    case 'price': {
      const p = value as Price;
      return <p>{p.incVat !== null ? number(p.incVat) : p.price !== null ? number(p.price) : ''}</p>;
    }
    case 'rating': {
      const r = value as Rating;
      return <p>{t('field_rating_value', { average: r.average ?? 0, count: r.count })}</p>;
    }
    case 'list':
      return <p>{(value as unknown[]).map((v) => (typeof v === 'object' ? JSON.stringify(v) : String(v))).join(', ')}</p>;
    case 'object':
      return null;
    default:
      return null;
  }
}

export function FieldView({ name, label, value, onOpenImage }: { name: string; label?: string; value: unknown; onOpenImage?: (image: Image) => void }) {
  const kind = fieldKind(value);
  // the raw stored string of an eztags field stays hidden: Exponential 6.0.15 answers its tags in <field>_tags (G11)
  if (kind === 'empty' || kind === 'object' || kind === 'metadata' || kind === 'tags') return null;
  const showLabel = kind !== 'richtext' && kind !== 'image';
  return (
    <section className="field" aria-label={label ?? humanize(name)}>
      {showLabel ? <h2 className="field-label eyebrow">{label ?? humanize(name)}</h2> : null}
      <FieldValue name={name} value={value} {...(onOpenImage ? { onOpenImage } : {})} />
    </section>
  );
}
