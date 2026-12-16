import * as lucide from 'lucide-react';
import icons from '../../../../design/icons.json';
import { ICONS } from '../../src/components/Icon';

const pascal = (kebab: string) => kebab.split('-').map((w) => w[0]!.toUpperCase() + w.slice(1)).join('');

describe('icons (design/icons.json)', () => {
  it('draws every semantic name with the Lucide glyph the map names', () => {
    for (const [name, map] of Object.entries(icons as Record<string, { lucide?: string }>)) {
      if (name.startsWith('$') || !map.lucide) continue;
      const expected = (lucide as unknown as Record<string, unknown>)[pascal(map.lucide)];
      expect(expected, `lucide-react has ${map.lucide}`).toBeDefined();
      expect((ICONS as Record<string, unknown>)[name], name).toBe(expected);
    }
  });
});
