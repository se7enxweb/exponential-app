import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { FieldEditor } from '../../src/editor/FieldEditor';
import { decodeField } from '../../src/editor/encode';
import { I18nProvider } from '../../src/i18n/i18n';

const wrap = (ui: React.ReactNode, locale = 'en') => render(<I18nProvider locale={locale}>{ui}</I18nProvider>);

describe('field editors', () => {
  it('labels a required text field and reports errors to assistive technology', async () => {
    const onChange = vi.fn();
    wrap(<FieldEditor field={{ identifier: 'title', name: 'Title', datatype: 'ezstring', required: true, description: 'Shown as the heading' }} value={decodeField('ezstring', 'Hi')} stored="Hi" error="This field is required." onChange={onChange} />);
    const input = screen.getByRole('textbox', { name: /Title/ });
    expect(input).toBeRequired();
    expect(input).toHaveAttribute('aria-invalid', 'true');
    expect(input).toHaveAccessibleDescription(/Shown as the heading.*This field is required/);
    await userEvent.type(input, '!');
    expect(onChange).toHaveBeenLastCalledWith({ kind: 'text', text: 'Hi!' });
  });
  it('edits a boolean as a switch', async () => {
    const onChange = vi.fn();
    wrap(<FieldEditor field={{ identifier: 'vegan', name: 'Vegan', datatype: 'ezboolean', required: false }} value={decodeField('ezboolean', '0')} stored="0" onChange={onChange} />);
    await userEvent.click(screen.getByRole('switch', { name: 'Vegan' }));
    expect(onChange).toHaveBeenCalledWith({ kind: 'boolean', value: true });
  });
  it('shows unknown datatypes read-only with a link to the website (Generic editor)', () => {
    wrap(<FieldEditor field={{ identifier: 'geo', name: 'Map', datatype: 'ezgmaplocation', required: false }} value={decodeField('ezgmaplocation', '1|2|Berlin')} stored="1|2|Berlin" onChange={vi.fn()} editOnSiteUrl="https://s/content/edit/1" />, 'de');
    expect(screen.getByText('1|2|Berlin')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'Auf der Website bearbeiten' })).toHaveAttribute('href', 'https://s/content/edit/1');
  });
});
