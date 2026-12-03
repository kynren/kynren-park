import { test, before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';

/**
 * Places inside a park section against a real Postgres.
 *
 * Skipped unless MIRROR_TEST_DATABASE_URL points at a DISPOSABLE database with the migrations applied (see
 * smeetz-mirror.db.test.ts). It deletes everything in the tables it uses.
 */
const url = process.env.MIRROR_TEST_DATABASE_URL ?? '';
const skip = url ? false : 'no MIRROR_TEST_DATABASE_URL (needs a disposable database)';

let prisma: any, manage: any;

before(async () => {
  if (skip) return;
  process.env.DATABASE_URL = url;
  const db = await import('@kynren/db');
  prisma = new db.PrismaClient({ adapter: db.createAdapter() });
  const { ManageController } = await import('../dist/admin/manage.controller.js');
  manage = new ManageController(prisma, {} as any);
});
after(async () => {
  if (prisma) await prisma.$disconnect();
});
beforeEach(async () => {
  if (skip) return;
  for (const t of ['ShowSession', 'WeeklySession', 'Favorite', 'Attraction', 'Restaurant', 'Shop', 'ShuttleStop', 'ShuttleRoute', 'PassportStamp', 'WalkEdge', 'PointOfInterest']) {
    await prisma.$executeRawUnsafe(`delete from "${t}"`);
  }
});

const pin = (type: string, name: string) => manage.createPoi({ type, name, lat: 54.671, lng: -1.679 });

test('moving a restaurant inside a section takes its old pin off the map', { skip }, async () => {
  const fruma = await pin('AREA', 'Fruma');
  const own = await pin('RESTAURANT', 'Pizza');
  const r = await manage.createRestaurant({ name: 'Pizza', poiId: own.id });
  const moved = await manage.updateRestaurant(r.id, { poiId: null, insidePoiId: fruma.id });
  assert.equal(moved.insidePoiId, fruma.id);
  assert.equal(moved.poiId, null);
  assert.equal(await prisma.pointOfInterest.findUnique({ where: { id: own.id } }), null);
  // placing it on the map again takes it out of the section
  const back = await pin('RESTAURANT', 'Pizza');
  const placed = await manage.updateRestaurant(r.id, { poiId: back.id });
  assert.equal(placed.insidePoiId, null);
});

test('an old pin that something else uses is kept', { skip }, async () => {
  const fruma = await pin('AREA', 'Fruma');
  const own = await pin('SHOP', 'Gifts');
  await prisma.passportStamp.create({ data: { code: 'ABCDEFGHJK', name: 'Gifts', poiId: own.id } });
  const s = await manage.createShop({ name: 'Gifts', poiId: own.id });
  await manage.updateShop(s.id, { insidePoiId: fruma.id });
  assert.ok(await prisma.pointOfInterest.findUnique({ where: { id: own.id } }));
});

test('only a park section can hold places, and it is never a place\'s own pin', { skip }, async () => {
  const toilets = await pin('RESTROOM', 'Toilets');
  const fruma = await pin('AREA', 'Fruma');
  await assert.rejects(manage.createRestaurant({ name: 'A', insidePoiId: toilets.id }), /Park section/);
  await assert.rejects(manage.createRestaurant({ name: 'B', insidePoiId: 'nothing' }), /Park section/);
  await assert.rejects(manage.createShop({ name: 'C', poiId: fruma.id }), /park section/);
  const a = await manage.createAttraction({ name: 'Play park', insidePoiId: fruma.id });
  assert.equal(a.insidePoiId, fruma.id);
});

test('a section with places in it keeps its type; deleting it keeps the places', { skip }, async () => {
  const fruma = await pin('AREA', 'Fruma');
  const r = await manage.createRestaurant({ name: 'Ice cream', insidePoiId: fruma.id });
  await assert.rejects(manage.updatePoi(fruma.id, { type: 'INFO' }), /places inside/);
  await manage.updatePoi(fruma.id, { type: 'AREA', name: 'Fruma village' });
  await manage.deletePoi(fruma.id);
  const left = await prisma.restaurant.findUnique({ where: { id: r.id } });
  assert.equal(left.insidePoiId, null);
});
