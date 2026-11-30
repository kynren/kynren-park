import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
// The compiled code: run `nest build` first (the npm script does).
import { keyFromLabel, uniqueKey, resolvePinType, cleanColor, cleanEmoji } from '../dist/admin/facility-category.util.js';
import { FacilityCategoriesController } from '../dist/admin/facility-categories.controller.js';
import { ManageController } from '../dist/admin/manage.controller.js';

test('a key is made from the name', () => {
  assert.equal(keyFromLabel('Charging point'), 'CHARGING_POINT');
  assert.equal(keyFromLabel('  Café & bar! '), 'CAFE_BAR');
  assert.equal(keyFromLabel('Wi-Fi'), 'WI_FI');
});

test('a key never repeats another or a place type', () => {
  assert.equal(uniqueKey('WATER', new Set(['WATER', 'WATER_2'])), 'WATER_3');
  assert.equal(uniqueKey('ATTRACTION', new Set()), 'ATTRACTION_2');
  assert.equal(uniqueKey('', new Set()), 'CATEGORY');
});

test('colours and symbols are checked', () => {
  assert.equal(cleanColor('#1B2B4B'), '#1b2b4b');
  assert.equal(cleanColor('red'), null);
  assert.equal(cleanEmoji('🚰'), '🚰');
  assert.equal(cleanEmoji('a long word'), null);
});

test('a spreadsheet can name a category by key or by its name', () => {
  const cats = [{ key: 'RESTROOM', label: 'Toilets' }, { key: 'CHARGING_POINT', label: 'Charging point' }];
  assert.equal(resolvePinType('restroom', cats), 'RESTROOM');
  assert.equal(resolvePinType('Toilets', cats), 'RESTROOM');
  assert.equal(resolvePinType('charging point', cats), 'CHARGING_POINT');
  assert.equal(resolvePinType('attraction', cats), 'ATTRACTION');
  assert.equal(resolvePinType('Unicorns', cats), 'INFO');
  assert.equal(resolvePinType('', cats), 'INFO');
});

// ---- the endpoints, against a small in-memory database
type Cat = { key: string; label: string; emoji: string; color: string; sortOrder: number; visible: boolean; builtIn: boolean };
type Pin = { id: string; type: string; name: string };
let cats: Cat[];
let pins: Pin[];

const prisma: any = {
  facilityCategory: {
    findMany: async () => [...cats].sort((a, b) => a.sortOrder - b.sortOrder),
    findUnique: async ({ where }: any) => cats.find((c) => c.key === where.key) ?? null,
    findFirst: async ({ where }: any) => cats.find((c) => c.key !== where.key.not && c.label.toLowerCase() === String(where.label.equals).toLowerCase()) ?? null,
    create: async ({ data }: any) => { cats.push(data); return data; },
    update: async ({ where, data }: any) => Object.assign(cats.find((c) => c.key === where.key)!, data),
    delete: async ({ where }: any) => { cats = cats.filter((c) => c.key !== where.key); return {}; },
  },
  pointOfInterest: {
    groupBy: async () => Object.entries(pins.reduce((m: Record<string, number>, p) => ({ ...m, [p.type]: (m[p.type] ?? 0) + 1 }), {})).map(([type, n]) => ({ type, _count: { _all: n } })),
    count: async ({ where }: any) => pins.filter((p) => p.type === where.type).length,
    updateMany: async ({ where, data }: any) => { pins.filter((p) => p.type === where.type).forEach((p) => Object.assign(p, data)); return {}; },
    create: async ({ data }: any) => { const p = { id: `p${pins.length + 1}`, ...data }; pins.push(p); return p; },
    update: async ({ where, data }: any) => Object.assign(pins.find((p) => p.id === where.id)!, data),
    createMany: async ({ data }: any) => { data.forEach((d: any, i: number) => pins.push({ id: `b${i}`, ...d })); return {}; },
  },
  $transaction: async (ops: Promise<unknown>[]) => Promise.all(ops),
};
const ctl = new FacilityCategoriesController(prisma);
const manage = new ManageController(prisma, {} as any);

beforeEach(() => {
  cats = [
    { key: 'RESTROOM', label: 'Toilets', emoji: '🚻', color: '#3a86c8', sortOrder: 0, visible: true, builtIn: true },
    { key: 'INFO', label: 'Information', emoji: 'ℹ️', color: '#6d5df6', sortOrder: 1, visible: true, builtIn: true },
  ];
  pins = [{ id: 'p1', type: 'RESTROOM', name: 'Toilets A' }, { id: 'p2', type: 'RESTROOM', name: 'Toilets B' }];
});

test('lists categories with how many pins use each', async () => {
  const list = await ctl.list();
  assert.deepEqual(list.map((c: any) => [c.key, c.inUse]), [['RESTROOM', 2], ['INFO', 0]]);
});

test('adds a new category at the end, with a key from its name', async () => {
  const c = await ctl.create({ label: 'Water refill', emoji: '🚰', color: '#2F6FBF' });
  assert.equal(c.key, 'WATER_REFILL');
  assert.equal(c.color, '#2f6fbf');
  assert.equal(c.sortOrder, 2);
  assert.equal(c.builtIn, false);
});

test('refuses a duplicate or empty name', async () => {
  await assert.rejects(() => ctl.create({ label: 'toilets' }), /already a category/);
  await assert.rejects(() => ctl.create({ label: '  ' }), /name/);
});

test('renames, recolours and hides a built-in category', async () => {
  await ctl.update('RESTROOM', { label: 'Loos', color: '#123456', visible: false, emoji: '🚽' });
  assert.deepEqual(cats[0], { ...cats[0], label: 'Loos', color: '#123456', visible: false, emoji: '🚽' });
  await assert.rejects(() => ctl.update('RESTROOM', { color: 'blue' }), /colour/);
  await assert.rejects(() => ctl.update('RESTROOM', { label: 'Information' }), /already a category/);
});

test('built-in categories cannot be deleted', async () => {
  await assert.rejects(() => ctl.remove('RESTROOM'), /built in/);
});

test('a category in use can only be deleted by moving its pins to another', async () => {
  await ctl.create({ label: 'Lockers' });
  pins.push({ id: 'p3', type: 'LOCKERS', name: 'Lockers by the gate' });
  await assert.rejects(() => ctl.remove('LOCKERS'), /1 facility uses "Lockers"/);
  await assert.rejects(() => ctl.remove('LOCKERS', 'LOCKERS'), /different category/);
  await assert.rejects(() => ctl.remove('LOCKERS', 'NOPE'), /does not exist/);
  const r = await ctl.remove('LOCKERS', 'INFO');
  assert.deepEqual(r, { deleted: true, moved: 1 });
  assert.equal(pins.find((p) => p.id === 'p3')!.type, 'INFO');
  assert.equal(cats.some((c) => c.key === 'LOCKERS'), false);
});

test('reorders, keeping any left out at the end', async () => {
  await ctl.create({ label: 'Lockers' });
  await ctl.reorder({ keys: ['LOCKERS', 'RESTROOM'] });
  assert.deepEqual([...cats].sort((a, b) => a.sortOrder - b.sortOrder).map((c) => c.key), ['LOCKERS', 'RESTROOM', 'INFO']);
});

test('a pin can only be given a category that exists (or be an attraction or restaurant pin)', async () => {
  await assert.rejects(() => manage.createPoi({ name: 'x', lat: 1, lng: 1, type: 'UNICORNS' }), /not a facility category/);
  const p = await manage.createPoi({ name: 'Info desk', lat: 1, lng: 1, type: 'info' });
  assert.equal(p.type, 'INFO');
  const a = await manage.createPoi({ name: 'Arena', lat: 1, lng: 1, type: 'ATTRACTION' });
  assert.equal(a.type, 'ATTRACTION');
  await assert.rejects(() => manage.updatePoi('p1', { type: 'NOPE' }), /not a facility category/);
});

test('a spreadsheet import files rows under the category it names', async () => {
  await manage.bulkCreatePois({ items: [{ name: 'Loo 3', lat: 1, lng: 1, type: 'Toilets' }, { name: 'Odd', lat: 1, lng: 1, type: 'Unicorns' }] });
  assert.equal(pins.find((p) => p.name === 'Loo 3')!.type, 'RESTROOM');
  assert.equal(pins.find((p) => p.name === 'Odd')!.type, 'INFO');
});
