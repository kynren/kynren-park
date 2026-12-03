/** The pin type of a park section (e.g. Fruma): one pin on the map, with the places inside it listed under it. */
export const SECTION_TYPE = 'AREA';

export interface SectionPin { id: string; name: string; type: string }
export interface Placed { name: string; poiId: string | null; insidePoiId?: string | null }

/** "In Fruma", "Own pin" or nothing, for a list of places. */
export function whereLabel(item: { poiId: string | null; insidePoiId?: string | null }, pins: SectionPin[]): string {
  if (item.insidePoiId) return `In ${pins.find((p) => p.id === item.insidePoiId)?.name ?? 'a section'}`;
  return item.poiId ? 'Own pin' : '';
}

/** The names of everything listed inside a section pin. */
export function insideOf(sectionId: string, ...lists: Placed[][]): string[] {
  return lists.flat().filter((x) => x.insidePoiId === sectionId).map((x) => x.name).sort((a, b) => a.localeCompare(b));
}
