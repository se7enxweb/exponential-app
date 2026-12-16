// SPDX-License-Identifier: GPL-2.0-or-later
// The rich text editor of spec section 9: paragraphs, H2–H4, bold, italic, link, lists, quote. Pasted HTML is
// cleaned to that subset; the value is written as simple HTML (FieldInput format HTML).
import DOMPurify from 'dompurify';
import { useEffect, useRef, type ClipboardEvent } from 'react';
import { useI18n } from '../i18n/i18n';

const TAGS = ['p', 'h2', 'h3', 'h4', 'strong', 'b', 'em', 'i', 'a', 'ul', 'ol', 'li', 'blockquote', 'br'];
export const cleanHtml = (html: string) => DOMPurify.sanitize(html, { ALLOWED_TAGS: TAGS, ALLOWED_ATTR: ['href'] });

export function RichTextEditor({ id, value, onChange, labelledBy, describedBy, invalid }: { id: string; value: string; onChange: (html: string) => void; labelledBy: string; describedBy?: string; invalid?: boolean }) {
  const { t } = useI18n();
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (ref.current && ref.current.innerHTML !== value && document.activeElement !== ref.current) ref.current.innerHTML = cleanHtml(value);
  }, [value]);
  const exec = (command: string, arg?: string) => {
    ref.current?.focus();
    document.execCommand(command, false, arg);
    onChange(cleanHtml(ref.current?.innerHTML ?? ''));
  };
  const onPaste = (e: ClipboardEvent<HTMLDivElement>) => {
    e.preventDefault();
    const html = e.clipboardData.getData('text/html');
    const text = e.clipboardData.getData('text/plain');
    document.execCommand('insertHTML', false, html ? cleanHtml(html) : text.split(/\n{2,}/).map((p) => `<p>${p.replace(/[&<>]/g, (c) => `&#${c.charCodeAt(0)};`)}</p>`).join(''));
  };
  const tools: [string, string, string?][] = [
    ['rte_bold', 'bold'],
    ['rte_italic', 'italic'],
    ['rte_heading2', 'formatBlock', 'h2'],
    ['rte_heading3', 'formatBlock', 'h3'],
    ['rte_heading4', 'formatBlock', 'h4'],
    ['rte_paragraph', 'formatBlock', 'p'],
    ['rte_bullets', 'insertUnorderedList'],
    ['rte_numbers', 'insertOrderedList'],
    ['rte_quote', 'formatBlock', 'blockquote'],
  ];
  return (
    <div className="rte">
      <div role="toolbar" aria-label={t('rte_toolbar_label')} aria-controls={id} className="rte-toolbar">
        {tools.map(([label, cmd, arg]) => (
          <button key={label} type="button" className="chip" onMouseDown={(e) => e.preventDefault()} onClick={() => exec(cmd, arg)}>
            {t(label)}
          </button>
        ))}
        <button
          type="button"
          className="chip"
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => {
            const url = window.prompt(t('rte_link_prompt'));
            if (url && /^(https?:|mailto:|\/)/i.test(url)) exec('createLink', url);
          }}
        >
          {t('rte_link')}
        </button>
      </div>
      <div
        id={id}
        ref={ref}
        className="textarea prose rte-area"
        contentEditable
        suppressContentEditableWarning
        role="textbox"
        aria-multiline="true"
        aria-labelledby={labelledBy}
        aria-describedby={describedBy}
        aria-invalid={invalid || undefined}
        onInput={() => onChange(cleanHtml(ref.current?.innerHTML ?? ''))}
        onPaste={onPaste}
      />
    </div>
  );
}
