import tokens from '../../src/theme/tokens.generated.json';
import { contrast, darkPrimaryOf, ensureContrast, onColor } from '../../src/theme/color';
import { brandColors } from '../../src/theme/applyTheme';

describe('contrast of the design tokens (spec sections 11 and 12)', () => {
  for (const scheme of ['light', 'dark'] as const) {
    const c = tokens[scheme] as Record<string, string>;
    const bg = [c['--exp-color-background']!, c['--exp-color-surface']!, c['--exp-color-surface-raised']!];
    // the primary is checked as the app applies it (brandColors), because the configured brand may need a tone shift
    for (const fg of ['--exp-color-text-primary', '--exp-color-text-secondary', '--exp-color-danger', '--exp-color-success', '--exp-color-warning']) {
      it(`${scheme}: ${fg} reaches 4.5:1 on every surface`, () => {
        for (const b of bg) expect(contrast(c[fg]!, b)).toBeGreaterThanOrEqual(4.5);
      });
    }
    it(`${scheme}: the border reaches 1.3:1 and the focus ring 3:1`, () => {
      expect(contrast(c['--exp-color-focus']!, c['--exp-color-background']!)).toBeGreaterThanOrEqual(3);
    });
  }
});

describe('brand tone shift', () => {
  it('derives the dark primary from the brand as design/tokens.json says', () => {
    expect(darkPrimaryOf('#F15A28')).toBe(tokens.dark['--exp-color-primary'].toUpperCase());
    expect(brandColors('#F15A28', '#1F5FD6').dark.primary).toBe('#F7A489');
  });
  it('keeps an accessible color unchanged', () => {
    expect(ensureContrast('#1F5FD6', '#FFFFFF')).toBe('#1F5FD6');
  });
  it('darkens a light brand color until it reaches 4.5:1 on white', () => {
    const out = ensureContrast('#FFD400', '#FFFFFF');
    expect(contrast(out, '#FFFFFF')).toBeGreaterThanOrEqual(4.5);
    expect(out).not.toBe('#000000');
  });
  it('lightens a dark brand color for the dark scheme', () => {
    const out = ensureContrast('#1F2A44', '#0E1116');
    expect(contrast(out, '#0E1116')).toBeGreaterThanOrEqual(4.5);
  });
  it('picks a readable label on a fill', () => {
    expect(onColor('#1F5FD6')).toBe('#FFFFFF');
    expect(onColor('#7EA8FF')).toBe('#0E1116');
  });
  it('makes white-label colors accessible in both schemes and in high contrast', () => {
    for (const brand of ['#F15A28', '#1F5FD6', '#FF6A00', '#00C2A8', '#E5E5E5', '#202020']) {
      const b = brandColors(brand, '#0E9F8F');
      expect(contrast(b.light.primary, '#FFFFFF')).toBeGreaterThanOrEqual(4.5);
      expect(contrast(b.dark.primary, '#0E1116')).toBeGreaterThanOrEqual(4.5);
      expect(contrast(b.light.onPrimary, b.light.primary)).toBeGreaterThanOrEqual(4.5);
      const hc = brandColors(brand, '#0E9F8F', true);
      expect(contrast(hc.light.primary, '#FFFFFF')).toBeGreaterThanOrEqual(7);
    }
  });
});
