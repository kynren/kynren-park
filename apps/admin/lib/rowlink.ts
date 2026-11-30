import type { KeyboardEvent, MouseEvent } from 'react';

/** Clicks on these, inside a row, do their own job and never open the row. */
const OWN_CONTROLS = 'button, a, input, select, textarea, label, summary, [role="switch"], [data-norow]';

/**
 * Props that make a whole table row open its record, the same as pressing its Edit button.
 * Buttons, links and fields inside the row keep working on their own, selecting text does not open
 * the row, and the row can be reached with Tab and opened with Enter or Space.
 *
 *   <tr key={a.id} {...rowLink(() => openEdit(a), a.active ? '' : 'rowdim')}>
 */
export function rowLink(open: () => void, className = '') {
  return {
    className: `rowlink ${className}`.trim(),
    tabIndex: 0,
    onClick: (e: MouseEvent<HTMLElement>) => {
      if ((e.target as HTMLElement).closest(OWN_CONTROLS)) return;
      if (typeof window !== 'undefined' && window.getSelection()?.toString()) return; // dragging to copy text
      open();
    },
    onKeyDown: (e: KeyboardEvent<HTMLElement>) => {
      if (e.target !== e.currentTarget) return;
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); open(); }
    },
  };
}
