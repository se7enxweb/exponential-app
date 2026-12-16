import { inAppRoute, prepareRichText } from '../../src/lib/richtext';

const origins = ['https://demo.example.com'];

describe('rich text', () => {
  it('removes scripts, event handlers and unknown tags', () => {
    const { html } = prepareRichText('<p onclick="x()">Hi<script>alert(1)</script><iframe src="https://e"></iframe></p>', origins, origins[0]!);
    expect(html).toBe('<p>Hi</p>');
  });
  it('makes site links routes of the app and opens other links outside', () => {
    const { html, routes } = prepareRichText('<p><a href="https://demo.example.com/healthy-eating/salad">a</a> <a href="https://other.org/x" target="_self">b</a></p>', origins, origins[0]!);
    expect(routes.get('https://demo.example.com/healthy-eating/salad')).toBe('/path/healthy-eating/salad');
    expect(html).toContain('data-route="/path/healthy-eating/salad"');
    expect(html).toContain('target="_blank" rel="noopener noreferrer"');
  });
  it('drops the empty anchors of the table of contents, lazy-loads images, wraps tables', () => {
    const { html } = prepareRichText('<a name="eztoc1"></a><img src="/var/a.jpg"><table><tr><td>1</td></tr></table>', origins, origins[0]!);
    expect(html).not.toContain('eztoc');
    expect(html).toContain('loading="lazy"');
    expect(html).toContain('src="https://demo.example.com/var/a.jpg"');
    expect(html).toContain('alt=""');
    expect(html).toMatch(/<div class="table-scroll"[^>]*><table>/);
  });
  it('keeps storage files and the API outside the app', () => {
    expect(inAppRoute('https://demo.example.com/var/site/storage/x.pdf', origins, origins[0]!)).toBeNull();
    expect(inAppRoute('https://demo.example.com/content/download/1/2', origins, origins[0]!)).toBeNull();
    expect(inAppRoute('https://demo.example.com/', origins, origins[0]!)).toBe('/');
    expect(inAppRoute('mailto:a@b.c', origins, origins[0]!)).toBeNull();
    expect(inAppRoute('/about', origins, origins[0]!)).toBe('/path/about');
  });
});
