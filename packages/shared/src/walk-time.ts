import { groundOfPicture, type GeoCalibration } from './geo-calibration.js';

/**
 * Rough walking times in the park, for "leave now" reminders: the straight line from the guest to the place, stretched
 * for paths that wind, at an easy walking pace. The same frame as the app (apps/mobile_flutter/lib/core/park_geo.dart):
 * places are stored as a latitude and longitude over PARK_BOUNDS, and turned into real positions with the map's
 * calibration when staff have set one.
 */
export const PARK_BOUNDS = { minLat: 54.668, maxLat: 54.675, minLng: -1.684, maxLng: -1.674 } as const;

// The same numbers as the app's own walking times (walkMinsToPoi in apps/mobile_flutter/lib/screens/map/map_logic.dart),
// so a reminder's "12-minute walk" matches what the app shows.
/** Paths are not straight lines: a quarter longer. */
export const PATH_STRETCH = 1.25;
/** A stroll: 80 metres a minute. */
export const METRES_PER_MINUTE = 80;
/** Further than this from the place and the guest is not in the park: a walking time would mean nothing. */
export const MAX_WALK_METRES = 2500;

export interface LatLng { lat: number; lng: number }

/** Great-circle distance in metres. */
export function metresBetween(a: LatLng, b: LatLng): number {
  const R = 6_371_000;
  const toRad = (d: number) => (d * Math.PI) / 180;
  const dLat = toRad(b.lat - a.lat);
  const dLng = toRad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

/** The real position of a place stored in the map's frame. Without a calibration the two frames are the same. */
export function groundOfMapFrame(calibration: GeoCalibration | null, place: LatLng): LatLng {
  if (!calibration) return place;
  const u = (place.lng - PARK_BOUNDS.minLng) / (PARK_BOUNDS.maxLng - PARK_BOUNDS.minLng);
  const v = (PARK_BOUNDS.maxLat - place.lat) / (PARK_BOUNDS.maxLat - PARK_BOUNDS.minLat);
  return groundOfPicture(calibration, u, v);
}

/**
 * Whole minutes to walk from a guest's real position to a place on the map, or null when the guest is too far away for
 * that to mean anything (not at the park). Never less than 1.
 */
export function walkMinutes(guest: LatLng, place: LatLng, calibration: GeoCalibration | null = null): number | null {
  const metres = metresBetween(guest, groundOfMapFrame(calibration, place));
  if (!Number.isFinite(metres) || metres > MAX_WALK_METRES) return null;
  return Math.max(1, Math.round((metres * PATH_STRETCH) / METRES_PER_MINUTE));
}
