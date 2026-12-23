import type { Content } from '@exponentialcms/client-typescript';
import { articleParts, bestImageUrl, fieldKind, humanize, parseTags, primaryImage, srcSet, teaserText } from '../../src/lib/fields';

const image = { alt: null, url: 'https://s/o.jpg', width: 1920, height: 1276, mimeType: 'image/jpeg', focalPoint: null, variations: [{ alias: 'small', url: 'https://s/s.jpg', width: 100, height: 66, mimeType: 'image/jpeg' }, { alias: 'large', url: 'https://s/l.jpg', width: 1024, height: 680, mimeType: 'image/jpeg' }] };
const rich = (html: string) => ({ html, text: html.replace(/<[^>]+>/g, ''), xml: null, links: [] });

const content = {
  id: 137, remoteId: 'r', classIdentifier: 'ng_article', className: 'Article', name: 'Mediterranean diet', language: 'eng-US', languages: ['eng-US'], mainLanguage: 'eng-US',
  published: '2022-01-01T00:00:00+00:00', modified: null, ownerId: 14, sectionId: 1, mainLocationId: 139, url: 'https://s/x', location: null, href: 'h',
  fields: {
    title: 'Mediterranean diet', teaser_title: 'Mediterranean diet', image, teaser_image: image,
    full_intro: rich('<p>Intro text.</p>'), teaser_intro: null, body: rich('<p>Body.</p>'),
    related_content: [], tags: '58|#38|#Mediterranean diet|#Health|#36|#36|#eng-US|#eng-US',
    metadata: { title: null, description: null, keywords: [], priority: null, change: 'daily', sitemapUse: true, canonicalUrl: null },
  },
} as unknown as Content;

describe('field values by shape', () => {
  it('recognizes the datatypes of the contract', () => {
    expect(fieldKind(null)).toBe('empty');
    expect(fieldKind([])).toBe('empty');
    expect(fieldKind(image)).toBe('image');
    expect(fieldKind(rich('<p>x</p>'))).toBe('richtext');
    expect(fieldKind(rich(''))).toBe('empty');
    expect(fieldKind('2022-10-19T02:14:25-07:00')).toBe('date');
    expect(fieldKind('plain')).toBe('text');
    expect(fieldKind(true)).toBe('boolean');
    expect(fieldKind([{ id: 1, remoteId: 'r', classIdentifier: 'c', name: 'n', mainLocationId: 2, url: null, href: 'h' }])).toBe('references');
    expect(fieldKind({ url: 'https://x', text: 'X' })).toBe('link');
    expect(fieldKind(content.fields.metadata)).toBe('metadata');
    expect(fieldKind(content.fields.tags)).toBe('tags');
    expect(fieldKind([{ id: 58, keyword: 'Mediterranean diet', remoteId: 'r', parentId: 36, mainTagId: 0, depth: 2, pathString: '/36/58/', languages: ['eng-US'] }])).toBe('taglist');
  });
  it('reads eztags keywords', () => {
    expect(parseTags('58|#38|#Mediterranean diet|#Health|#36|#36|#eng-US|#eng-US')).toEqual(['Mediterranean diet', 'Health']);
    expect(parseTags('58|#Mediterranean diet|#36|#eng-US')).toEqual(['Mediterranean diet']);
  });
  it('splits an article into lead, hero image and the rest', () => {
    const parts = articleParts(content);
    expect(parts.lead?.field).toBe('full_intro');
    expect(parts.image?.field).toBe('image');
    expect(parts.metadata).not.toBeNull();
    expect(parts.rest.map(([n]) => n)).toEqual(['body', 'tags']);
  });
  it('builds srcset and picks image sizes', () => {
    expect(srcSet(image)).toBe('https://s/s.jpg 100w, https://s/l.jpg 1024w, https://s/o.jpg 1920w');
    expect(bestImageUrl(image, 600)).toBe('https://s/l.jpg');
    expect(bestImageUrl(image, 4000)).toBe('https://s/o.jpg');
    expect(primaryImage(content, 'teaser')?.field).toBe('teaser_image');
  });
  it('makes teaser text and labels', () => {
    expect(teaserText(content)).toBe('Intro text.');
    expect(humanize('teaser_intro')).toBe('Teaser intro');
  });
});
