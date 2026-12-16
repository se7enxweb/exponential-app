import { decodeField, encodeField } from '../../src/editor/encode';

describe('field value encoding (spec section 9, one round trip per Core datatype)', () => {
  const roundTrip = (datatype: string, stored: string) => encodeField('f', datatype, decodeField(datatype, stored))?.value;
  it.each([
    ['ezstring', 'Power-up Smoothie'],
    ['eztext', 'Line one\nLine two'],
    ['ezemail', 'editor@example.org'],
    ['ezinteger', '42'],
    ['ezfloat', '3.5'],
    ['ezboolean', '1'],
    ['ezboolean', '0'],
    ['ezurl', 'https://www.example.org/smoothies|More smoothies'],
    ['ezurl', 'https://www.example.org'],
    ['ezselection', 'Red|Blue'],
    ['ezobjectrelationlist', '57-58-59'],
    ['ezobjectrelation', '57'],
    ['ezkeyword', 'smoothie, breakfast, vegan'],
    ['eztime', '12:30'],
  ])('%s keeps %s', (datatype, stored) => {
    expect(roundTrip(datatype, stored)).toBe(stored);
  });
  it('writes dates as Unix timestamps of local midnight and date-times of the local time', () => {
    const ts = String(Math.floor(new Date(2026, 11, 16).getTime() / 1000));
    expect(roundTrip('ezdate', ts)).toBe(ts);
    const dt = String(Math.floor(new Date(2026, 11, 16, 9, 30).getTime() / 1000));
    expect(roundTrip('ezdatetime', dt)).toBe(dt);
  });
  it('writes rich text as HTML and files as uploads with alt text', () => {
    expect(encodeField('body', 'ezxmltext', { kind: 'richtext', html: '<p>Hi</p>' })).toEqual({ identifier: 'body', value: '<p>Hi</p>', format: 'HTML' });
    expect(encodeField('image', 'ezimage', { kind: 'file', file: new Blob(['x']), alt: 'A cat' })).toEqual({ identifier: 'image', upload: null, value: 'A cat' });
    expect(encodeField('image', 'ezimage', { kind: 'file', file: null })).toBeNull();
  });
  it('reads times stored as seconds since midnight (older kernels)', () => {
    expect(decodeField('eztime', '45000')).toEqual({ kind: 'time', time: '12:30' });
    expect(decodeField('eztime', '9:05:00')).toEqual({ kind: 'time', time: '09:05' });
  });
  it('empties a number field instead of sending NaN', () => {
    expect(encodeField('n', 'ezinteger', { kind: 'integer', value: Number.NaN })?.value).toBe('');
  });
});
