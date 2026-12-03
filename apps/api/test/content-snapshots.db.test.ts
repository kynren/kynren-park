import { test, before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';

/**
 * Content snapshots against a real Postgres: taking one, comparing, restoring over changed content without losing any
 * guest data, undoing a restore, and the automatic snapshots.
 *
 * Skipped unless MIRROR_TEST_DATABASE_URL points at a DISPOSABLE database with the migrations applied (see
 * smeetz-mirror.db.test.ts). It deletes everything in the content and guest tables it uses.
 */
const url = process.env.MIRROR_TEST_DATABASE_URL ?? '';
const skip = url ? false : 'no MIRROR_TEST_DATABASE_URL (needs a disposable database)';

let prisma: any, service: any, AUTO_GAP_MS: number;

before(async () => {
  if (skip) return;
  process.env.DATABASE_URL = url;
  const db = await import('@kynren/db');
  prisma = new db.PrismaClient({ adapter: db.createAdapter() });
  const mod = await import('../dist/backups/snapshot.service.js');
  service = new mod.SnapshotService(prisma);
  AUTO_GAP_MS = mod.AUTO_GAP_MS;
});
after(async () => {
  if (prisma) await prisma.$disconnect();
});

const T = (s: string) => `"${s}"`;
beforeEach(async () => {
  if (skip) return;
  for (const t of ['ContentSnapshot', 'OrderItem', 'Order', 'Favorite', 'AttractionSeen', 'ItineraryItem', 'Itinerary', 'ShowSession', 'Ticket', 'Booking',
    'User', 'WeeklySession', 'MenuItem', 'Restaurant', 'ShopItem', 'Shop', 'Attraction', 'ShuttleStop', 'ShuttleRoute', 'PointOfInterest',
    'HomeScreen', 'ParkMap', 'TicketType', 'ContentPage', 'ManagedImage']) {
    await prisma.$executeRawUnsafe(`delete from ${T(t)}`);
  }
  await prisma.$executeRawUnsafe(`delete from "FacilityCategory" where "builtIn" = false`);
  service['lastAutoCheck'] = 0; // a restore in an earlier test counts as a fresh snapshot
});

const attraction = (id: string, slug: string, poiId: string | null, extra: Record<string, unknown> = {}) =>
  prisma.attraction.create({ data: { id, slug, name: slug, category: 'VIKINGS', synopsis: 's', durationMins: 20, media: [], poiId, ...extra } });

async function seed() {
  await prisma.pointOfInterest.createMany({ data: [
    { id: 'p1', type: 'ATTRACTION', name: 'Pin one', lat: 1, lng: 1 },
    { id: 'p2', type: 'ATTRACTION', name: 'Pin two', lat: 2, lng: 2 },
    { id: 'p3', type: 'RESTROOM', name: 'Toilets', lat: 3, lng: 3 },
  ] });
  await attraction('a1', 'vikings', 'p1', { images: ['https://park/api/media/' + 'b'.repeat(64)] });
  await attraction('a2', 'birds', 'p2');
  await prisma.weeklySession.create({ data: { id: 'w1', attractionId: 'a1', dayOfWeek: 6, start: '20:00', end: '21:00' } });
  await prisma.restaurant.create({ data: { id: 'r1', slug: 'hall', name: 'Great Hall' } });
  await prisma.menuItem.create({ data: { id: 'm1', restaurantId: 'r1', name: 'Pie', priceCents: 900, dietaryTags: ['gf'] } });
  await prisma.shop.create({ data: { id: 's1', slug: 'gifts', name: 'Gifts', poiId: null } });
  await prisma.shopItem.create({ data: { id: 'i1', shopId: 's1', name: 'Mug', variants: [{ name: 'Blue', priceCents: 500 }] } });
  await prisma.ticketType.create({ data: { id: 't1', name: 'Adult', category: 'ADULT', priceCents: 3000 } });
  await prisma.parkMap.create({ data: { id: 'map', name: 'Main', walkGrid: { w: 2, h: 1, bits: 'AA' }, isDefault: true } });
  await prisma.homeScreen.create({ data: { id: 'h1', name: 'Summer', isDefault: true, status: 'published', sections: [{ key: 'shows', visible: true }] } });
  await prisma.facilityCategory.create({ data: { key: 'CHARGING', label: 'Charging', emoji: '🔌', sortOrder: 20 } });
  // guest data that points at content
  await prisma.user.create({ data: { id: 'u1', email: 'guest@example.test' } });
  await prisma.favorite.create({ data: { id: 'f1', userId: 'u1', attractionId: 'a1' } });
  await prisma.order.create({ data: { id: 'o1', userId: 'u1', restaurantId: 'r1', pickupSlot: new Date(), totalCents: 900,
    items: { create: [{ id: 'oi1', menuItemId: 'm1', quantity: 1, priceCents: 900 }] } } });
}

test('a snapshot holds the content and no guest data; the same content is not taken twice', { skip }, async () => {
  await seed();
  const s = await service.take('manual', { label: 'Before the season', by: 'Sam' });
  assert.equal(s.skipped, false);
  assert.equal(s.counts.Attraction, 2);
  assert.equal(s.counts.FacilityCategory, 12); // the 11 built in, and one added
  const { file } = await service.file(s.id);
  assert.ok(!('User' in file.tables) && !('Favorite' in file.tables) && !('Order' in file.tables));
  assert.ok(!JSON.stringify(file).includes('guest@example.test'));
  assert.match(file.schema, /^\d{14}_\w+$/); // the newest migration
  const again = await service.take('auto', { dedupe: true });
  assert.deepEqual(again, { skipped: true, id: s.id });
});

test('a restore puts content back exactly, keeps every guest row, and hides what guests still use', { skip }, async () => {
  await seed();
  const snap = await service.take('manual', { label: 'good' });

  // A bad afternoon in the console:
  await prisma.attraction.update({ where: { id: 'a2' }, data: { poiId: null } });
  await prisma.attraction.update({ where: { id: 'a1' }, data: { name: 'Vikings (oops)', slug: 'vikings-old', poiId: 'p2' } });
  await prisma.attraction.delete({ where: { id: 'a2' } }); // nobody used it
  await attraction('a3', 'vikings', 'p1'); // takes a1's old slug and pin
  await prisma.favorite.create({ data: { id: 'f3', userId: 'u1', attractionId: 'a3' } });
  await attraction('a4', 'maze', null);
  await prisma.shop.delete({ where: { id: 's1' } });
  await prisma.restaurant.create({ data: { id: 'r2', slug: 'tavern', name: 'Tavern' } });
  await prisma.menuItem.create({ data: { id: 'm2', restaurantId: 'r1', name: 'Soup', priceCents: 500 } });
  await prisma.order.create({ data: { id: 'o2', userId: 'u1', restaurantId: 'r2', pickupSlot: new Date(), totalCents: 500,
    items: { create: [{ id: 'oi2', menuItemId: 'm2', quantity: 1, priceCents: 500 }] } } });
  await prisma.homeScreen.update({ where: { id: 'h1' }, data: { name: 'Broken', sections: [] } });
  await prisma.parkMap.update({ where: { id: 'map' }, data: { walkGrid: null } });
  await prisma.facilityCategory.delete({ where: { key: 'CHARGING' } });
  await prisma.pointOfInterest.create({ data: { id: 'p4', type: 'INFO', name: 'New info point', lat: 4, lng: 4 } });

  const detail = await service.detail(snap.id);
  const att = detail.changes.find((c: any) => c.table === 'Attraction');
  assert.deepEqual(att.back, ['birds']);
  assert.deepEqual(att.removed.sort(), ['maze', 'vikings']);
  assert.deepEqual(att.changed, ['vikings']);
  assert.equal(detail.missingPictures, 1); // the test picture was never stored

  const result = await service.restore(snap.id, 'Sam');
  assert.deepEqual(result.hidden.map((h: any) => `${h.table}:${h.name}`).sort(), ['Attraction:vikings', 'MenuItem:Soup', 'Restaurant:Tavern']);
  assert.ok(result.warnings.some((w: string) => /picture/.test(w)));

  const a1 = await prisma.attraction.findUnique({ where: { id: 'a1' } });
  assert.equal(a1.name, 'vikings');
  assert.equal(a1.slug, 'vikings');
  assert.equal(a1.poiId, 'p1');
  assert.deepEqual(a1.images, ['https://park/api/media/' + 'b'.repeat(64)]);
  const a2 = await prisma.attraction.findUnique({ where: { id: 'a2' } });
  assert.equal(a2.poiId, 'p2');
  const a3 = await prisma.attraction.findUnique({ where: { id: 'a3' } });
  assert.equal(a3.active, false);
  assert.equal(a3.poiId, null);
  assert.equal(a3.slug, 'vikings~a3');
  assert.equal(await prisma.attraction.findUnique({ where: { id: 'a4' } }), null);
  assert.equal((await prisma.weeklySession.findMany()).length, 1);
  assert.equal((await prisma.shopItem.findUnique({ where: { id: 'i1' } })).variants[0].name, 'Blue');
  assert.deepEqual((await prisma.parkMap.findUnique({ where: { id: 'map' } })).walkGrid, { w: 2, h: 1, bits: 'AA' });
  assert.equal((await prisma.homeScreen.findUnique({ where: { id: 'h1' } })).name, 'Summer');
  assert.ok(await prisma.facilityCategory.findUnique({ where: { key: 'CHARGING' } }));
  assert.equal(await prisma.pointOfInterest.findUnique({ where: { id: 'p4' } }), null);
  assert.equal((await prisma.restaurant.findUnique({ where: { id: 'r2' } })).active, false);
  assert.equal((await prisma.menuItem.findUnique({ where: { id: 'm2' } })).available, false);
  assert.deepEqual((await prisma.menuItem.findUnique({ where: { id: 'm1' } })).dietaryTags, ['gf']);

  // every guest row is still there
  assert.equal(await prisma.user.count(), 1);
  assert.deepEqual((await prisma.favorite.findMany({ orderBy: { id: 'asc' } })).map((f: any) => f.id), ['f1', 'f3']);
  assert.equal(await prisma.order.count(), 2);
  assert.equal(await prisma.orderItem.count(), 2);

  // and the safety copy undoes the restore
  const safety = await prisma.contentSnapshot.findUnique({ where: { id: result.safetySnapshotId } });
  assert.equal(safety.kind, 'before-restore');
  assert.equal(safety.createdBy, 'Sam');
  await service.restore(result.safetySnapshotId, 'Sam');
  assert.equal((await prisma.attraction.findUnique({ where: { id: 'a1' } })).name, 'Vikings (oops)');
  const back3 = await prisma.attraction.findUnique({ where: { id: 'a3' } });
  assert.equal(back3.slug, 'vikings');
  assert.equal(back3.active, true);
  assert.equal(back3.poiId, 'p1');
  assert.ok(await prisma.attraction.findUnique({ where: { id: 'a4' } }));
  assert.equal(await prisma.shop.count(), 0);
});

test('a restore that fails changes nothing', { skip }, async () => {
  await seed();
  const snap = await service.take('manual');
  await prisma.attraction.update({ where: { id: 'a1' }, data: { name: 'Changed' } });
  // break the stored snapshot: a weekly session pointing at an attraction that does not exist
  const { file } = await service.file(snap.id);
  file.tables.WeeklySession.push({ ...file.tables.WeeklySession[0], id: 'w-bad', attractionId: 'missing' });
  const logic = await import('../dist/backups/snapshot.logic.js');
  await prisma.contentSnapshot.update({ where: { id: snap.id }, data: { data: new Uint8Array(logic.encodeSnapshot(file)) } });
  await assert.rejects(service.restore(snap.id, null));
  assert.equal((await prisma.attraction.findUnique({ where: { id: 'a1' } })).name, 'Changed');
  assert.equal(await prisma.weeklySession.count(), 1);
});

test('a downloaded snapshot can be uploaded again and restored', { skip }, async () => {
  await seed();
  const snap = await service.take('manual');
  const { file } = await service.file(snap.id);
  const up = await service.importFile(JSON.stringify({ ...file, tables: { ...file.tables, User: [{ id: 'x' }] } }), 'Sam');
  assert.equal(up.kind, 'manual');
  assert.match(up.label, /Uploaded from a file/);
  assert.ok(!('User' in (await service.file(up.id)).file.tables));
  await assert.rejects(service.importFile('{"hello":1}', null), /not a Kynren/);
});

test('before staff edit: one automatic snapshot, then none for 15 minutes', { skip }, async () => {
  await seed();
  await service.beforeEdit('Sam');
  await service.beforeEdit('Sam');
  const autos = await prisma.contentSnapshot.findMany({ where: { kind: 'auto' } });
  assert.equal(autos.length, 1);
  assert.equal(autos[0].createdBy, 'Sam');
  // 15 minutes later, after a change, another one
  await prisma.$executeRawUnsafe(`update "ContentSnapshot" set "createdAt" = "createdAt" - interval '20 minutes'`); // keeps their order
  service['lastAutoCheck'] = 0;
  await prisma.attraction.update({ where: { id: 'a1' }, data: { name: 'Renamed' } });
  await service.beforeEdit('Alex');
  assert.equal(await prisma.contentSnapshot.count({ where: { kind: 'auto' } }), 2);
  // later still, but nothing changed: nothing new
  await prisma.$executeRawUnsafe(`update "ContentSnapshot" set "createdAt" = "createdAt" - interval '20 minutes'`); // keeps their order
  service['lastAutoCheck'] = 0;
  await service.beforeEdit('Alex');
  assert.equal(await prisma.contentSnapshot.count(), 2);
});
