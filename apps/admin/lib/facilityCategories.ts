'use client';

import { useCallback, useEffect, useState } from 'react';
import { api } from './api';

export interface FacilityCategory {
  key: string;
  label: string;
  emoji: string;
  color: string;
  sortOrder: number;
  visible: boolean;
  builtIn: boolean;
  /** how many map pins use it */
  inUse?: number;
}

/** The categories every park starts with: shown until the live list has loaded, or if it cannot be read. */
export const BUILT_IN_CATEGORIES: FacilityCategory[] = [
  { key: 'RESTROOM', label: 'Toilets', emoji: '🚻', color: '#3a86c8' },
  { key: 'FIRST_AID', label: 'First aid', emoji: '⛑️', color: '#e5544b' },
  { key: 'SHOP', label: 'Shops', emoji: '🛍️', color: '#8b6ff0' },
  { key: 'PARKING', label: 'Parking', emoji: '🅿️', color: '#6b6460' },
  { key: 'ACCESSIBILITY', label: 'Accessibility', emoji: '♿', color: '#3a86c8' },
  { key: 'BABY_CHANGING', label: 'Baby changing', emoji: '🍼', color: '#e2a53b' },
  { key: 'PICNIC', label: 'Picnic area', emoji: '🧺', color: '#2e8b57' },
  { key: 'ENTRANCE', label: 'Entrance', emoji: '🚪', color: '#22b365' },
  { key: 'INFO', label: 'Information', emoji: 'ℹ️', color: '#6d5df6' },
  { key: 'QUIET_SPACE', label: 'Quiet space', emoji: '🤫', color: '#6d5df6' },
  { key: 'AREA', label: 'Park section', emoji: '🏡', color: '#2e7d5b' },
].map((c, i) => ({ ...c, sortOrder: i, visible: true, builtIn: true }));

/** Pins that stand for an attraction or a restaurant rather than a facility. */
export const PLACE_PIN_TYPES: { key: string; label: string; color: string }[] = [
  { key: 'ATTRACTION', label: 'Attraction', color: '#e5544b' },
  { key: 'RESTAURANT', label: 'Restaurant', color: '#f5601e' },
];

/** The facility categories, live from the server (with how many pins use each), and a way to reload them. */
export function useFacilityCategories() {
  const [categories, setCategories] = useState<FacilityCategory[]>(BUILT_IN_CATEGORIES);
  const [loaded, setLoaded] = useState(false);
  const [error, setError] = useState('');
  const reload = useCallback(() => {
    api<FacilityCategory[]>('/admin/facility-categories')
      // built-in categories cannot be deleted, so an empty answer means an older server: keep the standard ones
      .then((c) => { if (Array.isArray(c) && c.length) setCategories(c); setLoaded(true); setError(''); })
      .catch(() => { setLoaded(true); setError('Could not load the facility categories; showing the standard ones.'); });
  }, []);
  useEffect(reload, [reload]);

  const byKey = new Map(categories.map((c) => [c.key, c]));
  return {
    categories,
    loaded,
    error,
    reload,
    /** a category's name, or a readable form of an unknown key */
    labelOf: (key: string) => byKey.get(key)?.label ?? PLACE_PIN_TYPES.find((p) => p.key === key)?.label ?? key.replace(/_/g, ' ').toLowerCase().replace(/^\w/, (c) => c.toUpperCase()),
    colorOf: (key: string) => byKey.get(key)?.color ?? PLACE_PIN_TYPES.find((p) => p.key === key)?.color ?? '#6b6460',
    emojiOf: (key: string) => byKey.get(key)?.emoji ?? '📍',
    isFacility: (key: string) => byKey.has(key),
  };
}
