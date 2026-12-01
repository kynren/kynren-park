/** Guest ratings: the shapes the API sends (GET /admin/guest/ratings) and how they are shown. */

export interface RatingRow {
  kind: 'attraction' | 'restaurant' | 'visit';
  targetId: string;
  name: string;
  count: number;
  average: number;
  /** How many gave 1, 2, 3, 4 and 5 stars. */
  stars: [number, number, number, number, number];
  comments: number;
}
export interface RatingsReport { from: string; summary: RatingRow[]; recommend: { yes: number; answered: number } | null }
export interface RatingComment { id: string; kind: string; targetId: string; date: string; stars: number; comment: string; recommend: boolean | null }

export const KIND_LABEL: Record<string, string> = { attraction: 'Show', restaurant: 'Restaurant', visit: 'The whole visit' };

/** An average as stars, to the nearest half: 3.7 -> ★★★½ (rounded, so 3.8 -> ★★★★). */
export function starsText(avg: number): string {
  const halves = Math.round(avg * 2);
  return '★'.repeat(Math.floor(halves / 2)) + (halves % 2 ? '½' : '');
}
