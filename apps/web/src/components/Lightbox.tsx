// SPDX-License-Identifier: GPL-2.0-or-later
// Image gallery (spec R3): every image of the object, zoom by click or pinch, arrows and swipe, Escape closes.
import { useEffect, useRef, useState } from 'react';
import type { Image } from '@exponentialcms/client-typescript';
import { useI18n } from '../i18n/i18n';
import { Icon } from './Icon';

export function Lightbox({ images, index, onClose }: { images: { image: Image; label: string }[]; index: number; onClose: () => void }) {
  const { t } = useI18n();
  const ref = useRef<HTMLDialogElement>(null);
  const [current, setCurrent] = useState(index);
  const [zoomed, setZoomed] = useState(false);
  const touchX = useRef<number | null>(null);
  const item = images[current];

  useEffect(() => {
    const dialog = ref.current;
    if (dialog && !dialog.open) dialog.showModal?.();
    return () => dialog?.close?.();
  }, []);

  const go = (delta: number) => {
    setZoomed(false);
    setCurrent((c) => (c + delta + images.length) % images.length);
  };

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'ArrowRight') go(1);
      else if (e.key === 'ArrowLeft') go(-1);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [images.length]);

  if (!item) return null;
  return (
    <dialog
      ref={ref}
      className="lightbox"
      aria-label={t('gallery_label', { current: current + 1, total: images.length })}
      onClose={onClose}
      onCancel={(e) => {
        e.preventDefault();
        onClose();
      }}
    >
      <div className="lightbox-bar">
        <span aria-live="polite">{t('gallery_position', { current: current + 1, total: images.length })}</span>
        <button type="button" className="icon-btn" onClick={onClose} aria-label={t('common_close')}>
          <Icon name="close" />
        </button>
      </div>
      <div
        className="lightbox-stage"
        onTouchStart={(e) => (touchX.current = e.touches.length === 1 ? e.touches[0]!.clientX : null)}
        onTouchEnd={(e) => {
          if (touchX.current === null || zoomed) return;
          const dx = e.changedTouches[0]!.clientX - touchX.current;
          if (Math.abs(dx) > 60) go(dx < 0 ? 1 : -1);
          touchX.current = null;
        }}
      >
        <img
          src={item.image.url ?? undefined}
          alt={item.image.alt ?? item.label}
          className={zoomed ? 'zoomed' : undefined}
          onClick={() => setZoomed((z) => !z)}
          style={{ cursor: zoomed ? 'zoom-out' : 'zoom-in' }}
        />
      </div>
      {images.length > 1 ? (
        <>
          <div className="lightbox-nav prev">
            <button type="button" className="icon-btn prev" onClick={() => go(-1)} aria-label={t('gallery_previous')}>
              <Icon name="chevron" />
            </button>
          </div>
          <div className="lightbox-nav next">
            <button type="button" className="icon-btn" onClick={() => go(1)} aria-label={t('gallery_next')}>
              <Icon name="chevron" />
            </button>
          </div>
        </>
      ) : null}
    </dialog>
  );
}
