import { test } from 'node:test';
import assert from 'node:assert/strict';
// The compiled code: run `nest build` first (the npm script does).
import {
  encodeSnapshot, decodeSnapshot, hashTables, countsOf, diffTables, mediaIdsIn, toPrune, nightlyDue, SNAPSHOT_FORMAT,
} from '../dist/backups/snapshot.logic.js';
import { CONTENT_TABLES, ident } from '../dist/backups/content-tables.js';
import { readStatus } from '../dist/backups/database-backups.js';
import { wantsSnapshot } from '../dist/backups/auto-snapshot.interceptor.js';

const file = (tables: Record<string, any[]>) => ({ format: SNAPSHOT_FORMAT, version: 1, takenAt: '2026-11-30T12:00:00.000Z', schema: 'x', tables });

test('a snapshot survives being stored and read back, gzipped or as a plain download', () => {
  const f = file({ Attraction: [{ id: 'a', name: 'Vikings', images: ['x'], sortOrder: 1 }] });
  assert.deepEqual(decodeSnapshot(encodeSnapshot(f as any)), f);
  assert.deepEqual(decodeSnapshot(Buffer.from(JSON.stringify(f))), f);
});

test('anything that is not a snapshot is refused', () => {
  assert.throws(() => decodeSnapshot(Buffer.from('not json')), /not a readable/);
  assert.throws(() => decodeSnapshot(Buffer.from(JSON.stringify({ tables: {} }))), /not a Kynren/);
  assert.throws(() => decodeSnapshot(Buffer.from(JSON.stringify({ ...file({}), tables: { Attraction: 'x' } }))), /damaged/);
  assert.throws(() => decodeSnapshot(Buffer.from(JSON.stringify({ ...file({}), tables: { Attraction: [[1]] } }))), /damaged/);
});

test('the same content always has the same hash, and any change changes it', () => {
  const a = { Attraction: [{ id: 'a', name: 'Vikings' }], Shop: [] };
  assert.equal(hashTables(a), hashTables(JSON.parse(JSON.stringify(a))));
  assert.notEqual(hashTables(a), hashTables({ ...a, Attraction: [{ id: 'a', name: 'Vikings!' }] }));
  assert.notEqual(hashTables(a), hashTables({ Attraction: a.Attraction })); // a table missing is not the same as an empty one
  assert.deepEqual(countsOf(a), { Attraction: 1, Shop: 0 });
});

test('no guest or staff data is ever in a snapshot', () => {
  const names = CONTENT_TABLES.map((t) => t.name);
  for (const forbidden of ['User', 'StaffUser', 'RolePermission', 'Booking', 'Ticket', 'Order', 'OrderItem', 'Itinerary', 'ItineraryItem',
    'Favorite', 'AttractionSeen', 'Notification', 'PushToken', 'RefreshToken', 'EmailVerification', 'SmeetzLinkedOrder', 'SmeetzOrder',
    'SmeetzOrderLine', 'SmeetzBuyer', 'ShowSession', 'Announcement', 'HealthCheck', 'MediaFile', 'ContentSnapshot', 'GroupPlan', 'Rating']) {
    assert.ok(!names.includes(forbidden), `${forbidden} must not be in a snapshot`);
  }
});

test('tables come after the tables they point at, and guest-used tables are merged, not replaced', () => {
  const pos = (n: string) => CONTENT_TABLES.findIndex((t) => t.name === n);
  assert.ok(pos('PointOfInterest') < pos('Attraction'));
  assert.ok(pos('PointOfInterest') < pos('ShuttleStop'));
  assert.ok(pos('ShuttleRoute') < pos('ShuttleStop'));
  assert.ok(pos('Attraction') < pos('WeeklySession'));
  assert.ok(pos('Restaurant') < pos('MenuItem'));
  assert.ok(pos('Shop') < pos('ShopItem'));
  for (const n of ['Attraction', 'Restaurant', 'MenuItem', 'TicketType']) {
    const t = CONTENT_TABLES.find((x) => x.name === n)!;
    assert.equal(t.mode, 'merge');
    assert.ok(t.hide && t.guestRefs?.length, `${n} hides rows guests use`);
  }
});

test('names put into SQL must be plain names', () => {
  assert.equal(ident('Attraction'), '"Attraction"');
  assert.throws(() => ident('x"; drop table y; --'));
});

test('the comparison says what a restore would bring back, remove and change, ignoring save times', () => {
  const snap = {
    Attraction: [
      { id: 'a', name: 'Vikings', synopsis: 'old', updatedAt: '1' },
      { id: 'b', name: 'Birds', updatedAt: '1' },
      { id: 'c', name: 'Horses', updatedAt: '1' },
    ],
  };
  const now = {
    Attraction: [
      { id: 'a', name: 'Vikings', synopsis: 'new', updatedAt: '2' },
      { id: 'c', name: 'Horses', updatedAt: '9' },
      { id: 'd', name: 'Dragons', updatedAt: '2' },
    ],
    Shop: [{ id: 's', name: 'Gifts' }],
  };
  assert.deepEqual(diffTables(snap, now), [
    { table: 'Attraction', label: 'Attractions and shows', back: ['Birds'], removed: ['Dragons'], changed: ['Vikings'] },
  ]);
  // a column added after the snapshot is not a change (a restore leaves it alone)
  assert.deepEqual(diffTables({ Shop: [{ id: 's', name: 'Gifts' }] }, { Shop: [{ id: 's', name: 'Gifts', newColumn: 1 }] }), []);
});

test('the pictures a snapshot needs are found by their hosted address', () => {
  const id = 'a'.repeat(64);
  assert.deepEqual(mediaIdsIn({ Attraction: [{ heroImage: `https://park/api/media/${id}`, images: [`/api/media/${id}`] }] }), [id]);
});

test('automatic snapshots: all kept for a week, then one a day to 60 days; ones staff took are kept', () => {
  const now = new Date('2026-11-30T12:00:00Z');
  const ago = (days: number, h = 0) => new Date(now.getTime() - days * 86_400_000 - h * 3_600_000);
  const list = [
    { id: 'new', kind: 'auto', createdAt: ago(0) },
    { id: 'week1', kind: 'auto', createdAt: ago(3) },
    { id: 'week2', kind: 'auto', createdAt: ago(3, 1) },
    { id: 'old-late', kind: 'auto', createdAt: ago(20) },
    { id: 'old-early', kind: 'nightly', createdAt: ago(20, 2) },
    { id: 'ancient', kind: 'before-restore', createdAt: ago(61) },
    { id: 'mine', kind: 'manual', createdAt: ago(400) },
  ];
  assert.deepEqual(toPrune(list as any, now).sort(), ['ancient', 'old-early']);
  // the newest one is never deleted, however old
  assert.deepEqual(toPrune([{ id: 'only', kind: 'auto', createdAt: ago(100) }] as any, now), []);
});

test('the nightly snapshot is due once a day after 02:00 UK time', () => {
  assert.equal(nightlyDue(null, new Date('2026-11-30T01:30:00Z')), false); // 01:30 in winter
  assert.equal(nightlyDue(null, new Date('2026-11-30T02:05:00Z')), true);
  assert.equal(nightlyDue(new Date('2026-11-30T02:05:00Z'), new Date('2026-11-30T20:00:00Z')), false);
  assert.equal(nightlyDue(new Date('2026-11-29T02:05:00Z'), new Date('2026-11-30T02:31:00Z')), true);
  assert.equal(nightlyDue(null, new Date('2026-07-01T01:30:00Z')), true); // 02:30 in summer time
});

test('the nightly database backups: late, failed, none or unreadable', () => {
  const now = new Date('2026-11-30T12:00:00Z');
  const ok = readStatus({ keepDays: 14, encrypted: true, offsite: false, lastRun: { ok: true, at: '2026-11-30T02:45:30Z', message: 'ok' },
    backups: [{ name: 'a.gpg', size: 10, takenAt: '2026-11-29T02:45:00Z' }, { name: 'b.gpg', size: 12, takenAt: '2026-11-30T02:45:00Z' }] }, now);
  assert.equal(ok.health, 'ok');
  assert.equal(ok.latest?.name, 'b.gpg');
  assert.equal(ok.keepDays, 14);
  assert.equal(readStatus({ backups: [{ name: 'a', size: 1, takenAt: '2026-11-28T02:45:00Z' }] }, now).health, 'late');
  assert.equal(readStatus({ lastRun: { ok: false, at: '2026-11-30T02:45:00Z', message: 'disk full' }, backups: [{ name: 'a', size: 1, takenAt: '2026-11-30T02:45:00Z' }] }, now).health, 'failed');
  assert.equal(readStatus({ backups: [] }, now).health, 'none');
  assert.equal(readStatus({ backups: [{ name: 'x', takenAt: 'garbage' }] }, now).backups.length, 0);
});

test('an automatic snapshot comes before staff changes, not guest requests, reads or the backup screens', () => {
  const staff = { type: 'staff' };
  assert.equal(wantsSnapshot({ method: 'PATCH', originalUrl: '/api/admin/attractions/x', user: staff }), true);
  assert.equal(wantsSnapshot({ method: 'DELETE', originalUrl: '/api/admin/pois/x', user: staff }), true);
  assert.equal(wantsSnapshot({ method: 'GET', originalUrl: '/api/admin/attractions', user: staff }), false);
  assert.equal(wantsSnapshot({ method: 'POST', originalUrl: '/api/itinerary', user: { type: 'user' } }), false);
  assert.equal(wantsSnapshot({ method: 'POST', originalUrl: '/api/admin/backups/snapshots/x/restore', user: staff }), false);
  assert.equal(wantsSnapshot({ method: 'POST', originalUrl: '/api/auth/staff/logout', user: staff }), false);
});
