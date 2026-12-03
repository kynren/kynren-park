/** Pin types that are not facility categories: these pins stand for an attraction or a restaurant. */
export const PLACE_TYPES = ['ATTRACTION', 'RESTAURANT'] as const;

/**
 * The categories the app has always had. The app looks some of them up by name (the nearest toilets and first aid,
 * the entrance and car park on a ticket, the accessibility page), so they can be renamed or hidden but not deleted.
 */
export const BUILT_IN_CATEGORY_KEYS = ['RESTROOM', 'FIRST_AID', 'SHOP', 'PARKING', 'ACCESSIBILITY', 'BABY_CHANGING', 'PICNIC', 'ENTRANCE', 'INFO', 'QUIET_SPACE', 'AREA'];

/** A category key made from its name: "Charging point" -> CHARGING_POINT. Accents are dropped; anything else becomes _. */
export function keyFromLabel(label: string): string {
  return label
    .normalize('NFD')
    .replace(/\p{Diacritic}/gu, '')
    .toUpperCase()
    .replace(/[^A-Z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .slice(0, 40);
}

/** The first key based on [base] that is not taken: BASE, BASE_2, BASE_3 ... */
export function uniqueKey(base: string, taken: Set<string>): string {
  const b = base || 'CATEGORY';
  if (!taken.has(b) && !(PLACE_TYPES as readonly string[]).includes(b)) return b;
  for (let i = 2; ; i++) {
    const k = `${b}_${i}`;
    if (!taken.has(k)) return k;
  }
}

/** A #rrggbb colour, or null. */
export function cleanColor(v: unknown): string | null {
  const s = String(v ?? '').trim();
  return /^#[0-9a-fA-F]{6}$/.test(s) ? s.toLowerCase() : null;
}

/** One emoji or short symbol (at most a few characters), or null. */
export function cleanEmoji(v: unknown): string | null {
  const s = String(v ?? '').trim();
  if (!s) return null;
  return [...s].length <= 4 ? s : null;
}

/**
 * The pin type to store for a value from a form or a spreadsheet: a known key as it is, a category's name
 * ("Toilets") as its key, otherwise [fallback].
 */
export function resolvePinType(value: unknown, categories: { key: string; label: string }[], fallback = 'INFO'): string {
  const raw = String(value ?? '').trim();
  if (!raw) return fallback;
  const upper = raw.toUpperCase();
  if ((PLACE_TYPES as readonly string[]).includes(upper)) return upper;
  const byKey = categories.find((c) => c.key === upper || c.key === keyFromLabel(raw));
  if (byKey) return byKey.key;
  const byLabel = categories.find((c) => c.label.trim().toLowerCase() === raw.toLowerCase());
  return byLabel ? byLabel.key : fallback;
}
