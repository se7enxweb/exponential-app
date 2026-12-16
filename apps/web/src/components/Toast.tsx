// SPDX-License-Identifier: GPL-2.0-or-later
import { createContext, useCallback, useContext, useMemo, useRef, useState, type ReactNode } from 'react';

interface ToastItem {
  id: number;
  message: string;
  action?: { label: string; run: () => void };
}

const ToastContext = createContext<(message: string, action?: ToastItem['action']) => void>(() => undefined);

/** Toasts are announced in a polite live region (spec section 12). */
export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<ToastItem[]>([]);
  const next = useRef(1);
  const show = useCallback((message: string, action?: ToastItem['action']) => {
    const id = next.current++;
    setItems((list) => [...list.slice(-2), { id, message, ...(action ? { action } : {}) }]);
    window.setTimeout(() => setItems((list) => list.filter((t) => t.id !== id)), action ? 8000 : 4000);
  }, []);
  const value = useMemo(() => show, [show]);
  return (
    <ToastContext.Provider value={value}>
      {children}
      <div className="toast-region" role="status" aria-live="polite">
        {items.map((item) => (
          <div key={item.id} className="toast">
            <span>{item.message}</span>
            {item.action ? (
              <button type="button" className="btn-link" onClick={item.action.run}>
                {item.action.label}
              </button>
            ) : null}
          </div>
        ))}
      </div>
    </ToastContext.Provider>
  );
}

export function useToast() {
  return useContext(ToastContext);
}
