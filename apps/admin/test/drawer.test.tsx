import { describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import { Drawer } from '../components/Drawer';

describe('Drawer (the side panel every form opens in)', () => {
  it('shows its content in a dialog on the right', () => {
    render(<Drawer onClose={() => undefined}><h2>Edit attraction</h2></Drawer>);
    const dialog = screen.getByRole('dialog');
    expect(dialog.className).toContain('drawer');
    expect(screen.getByText('Edit attraction')).toBeTruthy();
  });

  it('closes on the close button, on the dimmed page and on Escape', () => {
    const onClose = vi.fn();
    const { container } = render(<Drawer onClose={onClose}><p>x</p></Drawer>);
    fireEvent.click(screen.getByLabelText('Close'));
    fireEvent.click(container.querySelector('.drawer-scrim')!);
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(onClose).toHaveBeenCalledTimes(3);
  });

  it('does not close when clicking inside the panel', () => {
    const onClose = vi.fn();
    render(<Drawer onClose={onClose}><button>inside</button></Drawer>);
    fireEvent.click(screen.getByText('inside'));
    expect(onClose).not.toHaveBeenCalled();
  });

  it('only the top drawer closes on Escape', () => {
    const outer = vi.fn(), inner = vi.fn();
    render(<><Drawer onClose={outer}><p>a</p></Drawer><Drawer onClose={inner}><p>b</p></Drawer></>);
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(inner).toHaveBeenCalledTimes(1);
    expect(outer).not.toHaveBeenCalled();
  });

  it('leaves Escape to a confirm dialog shown on top of it', () => {
    const onClose = vi.fn();
    render(<><Drawer onClose={onClose}><p>a</p></Drawer><div className="modal-back" /></>);
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(onClose).not.toHaveBeenCalled();
  });

  it('widens and narrows, and remembers the choice for next time', () => {
    const { unmount } = render(<Drawer onClose={() => undefined}><p>a</p></Drawer>);
    fireEvent.click(screen.getByLabelText('Make the panel wider'));
    expect(screen.getByRole('dialog').className).toContain('wide');
    expect(localStorage.getItem('kynren_admin_drawer_wide')).toBe('1');
    unmount();
    render(<Drawer onClose={() => undefined}><p>a</p></Drawer>);
    expect(screen.getByRole('dialog').className).toContain('wide');
    fireEvent.click(screen.getByLabelText('Make the panel narrower'));
    expect(screen.getByRole('dialog').className).not.toContain('wide');
    expect(localStorage.getItem('kynren_admin_drawer_wide')).toBe('0');
  });

  it('keeps clicks from reaching the table row that opened it', () => {
    const rowClick = vi.fn();
    render(<div onClick={rowClick}><Drawer onClose={() => undefined}><button>Save</button></Drawer></div>);
    fireEvent.click(screen.getByText('Save'));
    expect(rowClick).not.toHaveBeenCalled();
  });

  it('uses the requested width, never narrower than a usable panel', () => {
    render(<Drawer onClose={() => undefined} width={300}><p>a</p></Drawer>);
    expect(screen.getByRole('dialog').style.getPropertyValue('--drawer-w')).toBe('440px');
  });
});
