// SPDX-License-Identifier: GPL-2.0-or-later
import { Link } from 'react-router';
import type { Content } from '@exponentialcms/client-typescript';
import { useI18n } from '../i18n/i18n';
import { primaryImage, srcSet, teaserText } from '../lib/fields';
import { useApp } from '../state/AppContext';
import { Icon } from './Icon';

export function contentRoute(content: Pick<Content, 'id' | 'location' | 'mainLocationId'>): string {
  const locationId = content.location?.id ?? content.mainLocationId;
  return locationId ? `/location/${locationId}` : `/content/${content.id}`;
}

function monogram(name: string) {
  return name
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((w) => w[0]!.toUpperCase())
    .join('');
}

export function ContentCard({ content, headingLevel = 3 }: { content: Content; headingLevel?: 2 | 3 }) {
  const { t, date } = useI18n();
  const { prefs } = useApp();
  const image = prefs.dataSaver ? null : primaryImage(content, 'teaser');
  const excerpt = teaserText(content);
  const Heading = `h${headingLevel}` as const;
  return (
    <article className="card">
      <div className={image ? 'card-media' : 'card-media card-media-empty'}>
        {image ? (
          <img src={image.image.url ?? undefined} srcSet={srcSet(image.image)} sizes="(min-width: 1024px) 22rem, (min-width: 600px) 45vw, 100vw" alt="" loading="lazy" decoding="async" width={image.image.width ?? undefined} height={image.image.height ?? undefined} />
        ) : (
          <span className="monogram" aria-hidden="true">{monogram(content.name)}</span>
        )}
      </div>
      <div className="card-body">
        <span className="eyebrow">{content.className}</span>
        <Heading className="card-title">
          <Link to={contentRoute(content)}>{content.name}</Link>
        </Heading>
        {excerpt ? <p className="card-excerpt">{excerpt}</p> : null}
        <div className="card-meta">
          {content.published ? <time dateTime={content.published}>{date(content.published)}</time> : null}
          {content.location?.hidden ? (
            <span className="badge badge-warning"><Icon name="hide" size={14} />{t('content_hidden_badge')}</span>
          ) : null}
        </div>
      </div>
    </article>
  );
}

export function ContentRow({ content }: { content: Content }) {
  const { t, date } = useI18n();
  const { prefs, config } = useApp();
  const image = prefs.dataSaver ? null : primaryImage(content, 'teaser');
  const thumb = image?.image.variations.find((v) => v.alias === config.media.thumbnailAlias)?.url ?? image?.image.url ?? null;
  return (
    <li>
      <Link className="list-row" to={contentRoute(content)}>
        <span className="list-thumb">{thumb ? <img src={thumb} alt="" loading="lazy" /> : <Icon name="drafts" />}</span>
        <span className="list-text">
          <strong>{content.name}</strong>
          <span>
            {content.className}
            {content.modified ? ` · ${date(content.modified)}` : ''}
          </span>
        </span>
        {content.location?.hidden ? <span className="badge badge-warning">{t('content_hidden_badge')}</span> : null}
        <Icon name="chevron" className="list-chevron" />
      </Link>
    </li>
  );
}
