import { BUILT_IN_CONFIG, mergeConfig } from '../../src/config/config';
import { docLinks, docsUrl, tryOnline } from '../../src/lib/docs';
import en from '../../src/i18n/en.json';
import de from '../../src/i18n/de.json';

describe('documentation links (spec S2)', () => {
  it('puts doc.exponential.earth first, then the guides, eZpedia and the website', () => {
    expect(docsUrl(BUILT_IN_CONFIG)).toBe('https://doc.exponential.earth');
    expect(docLinks(BUILT_IN_CONFIG).map((l) => l.url)).toEqual([
      'https://doc.exponential.earth',
      'https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md',
      'https://github.com/se7enxweb/exponential/blob/main/doc/eng-us/headless/oauth-for-apps.md',
      'https://ezpedia.exponential.earth',
      'https://exponential.earth',
    ]);
  });
  it('keeps doc.exponential.earth when a white-label configuration leaves docsUrl out', () => {
    expect(docsUrl(mergeConfig({ app: { name: 'X' }, support: { docsUrl: null } }, () => undefined))).toBe('https://doc.exponential.earth');
  });
  it('links both online demos', () => {
    expect(tryOnline(BUILT_IN_CONFIG).map((l) => l.url)).toEqual([
      'https://se7enxweb.github.io/exponential-app/',
      'https://se7enxweb.github.io/exponential-app/web/',
      'https://se7enxweb.github.io/exponential-app/web/about',
    ]);
  });
  it('has the labels in English and German', () => {
    for (const l of docLinks(BUILT_IN_CONFIG)) {
      expect((en as Record<string, string>)[l.key]).toBeTruthy();
      expect((de as Record<string, string>)[l.key]).toBeTruthy();
    }
    expect(de.docs_title).toBe('Dokumentation');
    expect(de.try_title).toBe('Online ausprobieren');
  });
});
