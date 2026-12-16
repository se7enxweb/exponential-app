import { DEFAULT_CONFIG, mergeConfig } from '../../src/config/config';
import shared from '../../../../config/app.config.json';

describe('white-label configuration', () => {
  it('reads the shared default configuration without warnings', () => {
    const warn = vi.fn();
    const config = mergeConfig(shared, warn);
    expect(warn).not.toHaveBeenCalled();
    expect(config.app.name).toBe('Exponential');
    expect(config.sites.list[0]?.baseUrl).toBe('https://demo.exponential.earth');
  });
  it('fills missing keys with the defaults', () => {
    const config = mergeConfig({ app: { name: 'Acme News' } }, () => undefined);
    expect(config.app.name).toBe('Acme News');
    expect(config.brand.primary).toBe(DEFAULT_CONFIG.brand.primary);
    expect(config.modes).toEqual({ reader: true, editor: true, admin: true });
  });
  it('ignores unknown keys and wrong types with a warning', () => {
    const warn = vi.fn();
    const config = mergeConfig({ app: { name: 'X', colour: 'red' }, modes: { editor: 'no' }, extra: 1 }, warn);
    expect(config.modes.editor).toBe(true);
    expect(warn).toHaveBeenCalledTimes(3);
  });
  it('drops sites without https and keeps a reader-only brand', () => {
    const config = mergeConfig({ app: { name: 'R' }, modes: { editor: false, admin: false }, sites: { list: [{ id: 'a', name: 'A', baseUrl: 'http://a' }, { id: 'b', name: 'B', baseUrl: 'https://b' }] } }, () => undefined);
    expect(config.sites.list.map((s) => s.id)).toEqual(['b']);
    expect(config.modes).toEqual({ reader: true, editor: false, admin: false });
  });
  it('refuses a brand color that is not #RRGGBB', () => {
    expect(mergeConfig({ app: { name: 'X' }, brand: { primary: 'blue' } }, () => undefined).brand.primary).toBe('#F15A28');
  });
});
