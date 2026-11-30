'use client';

import { useEffect, useRef, useState, type ReactNode } from 'react';

const WIDE_KEY = 'kynren_admin_drawer_wide';

// Open drawers, newest last: Escape closes only the one on top.
const stack: number[] = [];
let nextId = 1;

function readWide(): boolean {
  try { return localStorage.getItem(WIDE_KEY) === '1'; } catch { return false; }
}

/**
 * The right-hand side panel every create, edit and preview form opens in. It slides in over the page, can be
 * widened (the choice is remembered), and closes on the close button, a click on the dimmed page, or Escape.
 */
export function Drawer({ onClose, width = 520, label, children }: {
  onClose: () => void;
  /** Width in pixels when not widened. */
  width?: number;
  /** Name for screen readers; the form's own heading is used when left out. */
  label?: string;
  children: ReactNode;
}) {
  const [wide, setWide] = useState(false);
  const panel = useRef<HTMLDivElement>(null);
  const id = useRef(0);
  const close = useRef(onClose);
  close.current = onClose;

  useEffect(() => {
    setWide(readWide());
    id.current = nextId++;
    stack.push(id.current);
    const before = document.activeElement as HTMLElement | null;
    panel.current?.focus({ preventScroll: true });
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape' || stack[stack.length - 1] !== id.current) return;
      // a confirm dialog on top of the drawer handles its own Escape
      if (document.querySelector('.modal-back')) return;
      e.preventDefault();
      close.current();
    };
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('keydown', onKey);
      const i = stack.indexOf(id.current);
      if (i >= 0) stack.splice(i, 1);
      before?.focus?.({ preventScroll: true });
    };
  }, []);

  const toggleWide = () => {
    setWide((w) => {
      try { localStorage.setItem(WIDE_KEY, w ? '0' : '1'); } catch { /* the choice lasts this visit only */ }
      return !w;
    });
  };

  return (
    // Clicks inside never reach whatever table row or card opened the drawer.
    <div className="drawer-root" onClick={(e) => e.stopPropagation()}>
      <div className="drawer-scrim" onClick={() => close.current()} aria-hidden />
      <div
        ref={panel}
        className={`drawer ${wide ? 'wide' : ''}`}
        style={{ ['--drawer-w' as string]: `${Math.max(width, 440)}px` }}
        role="dialog"
        aria-modal="true"
        aria-label={label}
        tabIndex={-1}
      >
        <div className="drawer-tools">
          <button type="button" className="drawer-btn drawer-expand" onClick={toggleWide} aria-label={wide ? 'Make the panel narrower' : 'Make the panel wider'} title={wide ? 'Narrower' : 'Wider'}>
            {wide ? (
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M14 10l7-7M14 10V5M14 10h5M10 14l-7 7M10 14v5M10 14H5" /></svg>
            ) : (
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M15 3h6v6M21 3l-7 7M9 21H3v-6M3 21l7-7" /></svg>
            )}
          </button>
          <button type="button" className="drawer-btn" onClick={() => close.current()} aria-label="Close" title="Close (Esc)">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><path d="M6 6l12 12M18 6L6 18" /></svg>
          </button>
        </div>
        {children}
      </div>
    </div>
  );
}
