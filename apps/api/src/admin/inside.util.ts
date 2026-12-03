import { BadRequestException } from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service.js';

/** The pin type of a park section (e.g. Fruma): one pin on the map, with the places inside it listed under it. */
export const SECTION_TYPE = 'AREA';

export interface Location {
  poiId?: string | null;
  insidePoiId?: string | null;
}

const idOf = (v: unknown): string | null => (typeof v === 'string' && v ? v : null);

/**
 * Where a create or update puts a place: on a pin of its own or inside a park section, never both. Choosing one clears
 * the other. A field the request does not mention is left alone.
 */
export function locationChange(b: { poiId?: unknown; insidePoiId?: unknown }): Location {
  const inside = idOf(b.insidePoiId);
  if (inside) return { insidePoiId: inside, poiId: null };
  const own = idOf(b.poiId);
  if (own) return { poiId: own, insidePoiId: null };
  const out: Location = {};
  if (b.poiId !== undefined) out.poiId = null;
  if (b.insidePoiId !== undefined) out.insidePoiId = null;
  return out;
}

/** Refuses "inside" anything but a "Park section" pin, and a section pin used as a place's own pin. */
export async function checkLocation(prisma: PrismaService, loc: Location): Promise<void> {
  const typeOf = async (id: string) => (await prisma.pointOfInterest.findUnique({ where: { id }, select: { type: true } }))?.type;
  if (loc.insidePoiId && (await typeOf(loc.insidePoiId)) !== SECTION_TYPE) {
    throw new BadRequestException('Choose a map pin of the type "Park section" to put this inside.');
  }
  if (loc.poiId && (await typeOf(loc.poiId)) === SECTION_TYPE) {
    throw new BadRequestException('That pin is a park section. Choose it under "Inside a park section" instead.');
  }
}

/**
 * The pin a place used to have, once it has moved inside a section: it is taken off the map so the section shows one
 * pin. It is kept when anything else still uses it (a shuttle stop, a walking time, a passport stamp, another place).
 */
export async function retireOwnPin(prisma: PrismaService, poiId: string | null | undefined): Promise<boolean> {
  if (!poiId) return false;
  const uses = await Promise.all([
    prisma.attraction.count({ where: { OR: [{ poiId }, { insidePoiId: poiId }] } }),
    prisma.restaurant.count({ where: { OR: [{ poiId }, { insidePoiId: poiId }] } }),
    prisma.shop.count({ where: { OR: [{ poiId }, { insidePoiId: poiId }] } }),
    prisma.shuttleStop.count({ where: { poiId } }),
    prisma.walkEdge.count({ where: { OR: [{ fromPoiId: poiId }, { toPoiId: poiId }] } }),
    prisma.passportStamp.count({ where: { poiId } }),
  ]);
  if (uses.some((n) => n > 0)) return false;
  await prisma.pointOfInterest.deleteMany({ where: { id: poiId } });
  return true;
}
