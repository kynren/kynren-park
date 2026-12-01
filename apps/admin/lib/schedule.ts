/** A live change is for this row if the ids match, or (for a row still under its weekly-slot id) the show and start do. */
export function sameShow(
  s: { id: string; startTime: string; attractionId?: string; attraction: { id: string } },
  e: { id: string; attractionId: string; startTime?: string },
): boolean {
  return s.id === e.id || (!!e.startTime && (s.attractionId ?? s.attraction.id) === e.attractionId && s.startTime === e.startTime);
}
