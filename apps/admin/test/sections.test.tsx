import { describe, it, expect, vi, afterEach } from 'vitest';
import { render, screen, fireEvent, cleanup } from '@testing-library/react';
import { SectionSelect } from '../components/SectionSelect';
import { insideOf, whereLabel } from '../lib/sections';

afterEach(cleanup);

const pins = [
  { id: 'fruma', name: 'Fruma', type: 'AREA' },
  { id: 'wc', name: 'Toilets', type: 'RESTROOM' },
];

describe('park sections', () => {
  it('offers only section pins, and says the old pin comes off', () => {
    const onChange = vi.fn();
    const { rerender } = render(<SectionSelect pins={pins} value="" hasOwnPin onChange={onChange} />);
    const options = screen.getAllByRole('option').map((o) => o.textContent);
    expect(options).toEqual(['— no, it has its own place —', 'Fruma']);
    fireEvent.change(screen.getByLabelText('Inside a park section'), { target: { value: 'fruma' } });
    expect(onChange).toHaveBeenCalledWith('fruma');
    rerender(<SectionSelect pins={pins} value="fruma" hasOwnPin onChange={onChange} />);
    expect(screen.getByText(/comes off the map when you save/)).toBeTruthy();
  });

  it('explains how to make a section when there is none', () => {
    render(<SectionSelect pins={[pins[1]]} value="" onChange={() => undefined} />);
    expect(screen.getByText(/add a pin of the type "Park section"/)).toBeTruthy();
  });

  it('names where a place is, and what a section holds', () => {
    expect(whereLabel({ poiId: null, insidePoiId: 'fruma' }, pins)).toBe('In Fruma');
    expect(whereLabel({ poiId: 'x', insidePoiId: null }, pins)).toBe('Own pin');
    expect(whereLabel({ poiId: null }, pins)).toBe('');
    expect(insideOf('fruma', [{ name: 'Pizza', poiId: null, insidePoiId: 'fruma' }], [{ name: 'Gifts', poiId: null, insidePoiId: 'fruma' }, { name: 'Other', poiId: 'p' }])).toEqual(['Gifts', 'Pizza']);
  });
});
