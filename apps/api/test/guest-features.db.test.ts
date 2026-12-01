import { test, before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';

/**
 * The guest features against a real Postgres: group plans, ratings, a show's crowd level going out live, the bundle's
 * passport and cache tag, and the "leave now" and "heading home" pushes.
 *
 * Skipped unless MIRROR_TEST_DATABASE_URL points at a DISPOSABLE database with the migrations applied (see
 * smeetz-mirror.db.test.ts). It deletes everything in the tables it uses.
 */
const url = process.env.MIRROR_TEST_DATABASE_URL ?? '';
const skip = url ? false : 'no MIRROR_TEST_DATABASE_URL (needs a disposable database)';

let prisma: any, groups: any, ratings: any, guestAdmin: any, guest: any, schedule: any, reminders: any, sync: any;
let emitted: any[], pushed: { users: string[]; action: string; fallback: any; vars: any }[];

before(async () => {
  if (skip) return;
  process.env.DATABASE_URL = url;
  const db = await import('@kynren/db');
  prisma = new db.PrismaClient({ adapter: db.createAdapter() });
  const g = await import('../dist/guest/guest.controller.js');
  const { GuestService } = await import('../dist/guest/guest.service.js');
  const { ScheduleService } = await import('../dist/schedule/schedule.service.js');
  const { ItineraryRemindersService } = await import('../dist/itinerary/itinerary-reminders.service.js');
  const { SyncController } = await import('../dist/sync/sync.controller.js');
  const realtime = { emit: (event: string, payload: unknown, date: string) => emitted.push({ event, payload, date }) };
  const push = { sendTemplatedToUsers: async (users: string[], action: string, fallback: any, vars: any) => { pushed.push({ users, action, fallback, vars }); } };
  guest = new GuestService(prisma);
  groups = new g.GroupsController(prisma);
  ratings = new g.RatingsController(prisma);
  guestAdmin = new g.GuestAdminController(prisma, guest);
  schedule = new ScheduleService(prisma, realtime as any, push as any);
  reminders = new ItineraryRemindersService(prisma, push as any);
  sync = new SyncController(prisma, schedule, guest);
});
after(async () => {
  if (prisma) await prisma.$disconnect();
});
beforeEach(async () => {
  if (skip) return;
  emitted = [];
  pushed = [];
  for (const t of ['ItineraryItem', 'Itinerary', 'ShowSession', 'WeeklySession', 'Favorite', 'User', 'Attraction', 'PointOfInterest', 'GroupPlan', 'Rating', 'PassportStamp', 'Restaurant', 'ShuttleStop', 'ShuttleRoute']) {
    await prisma.$executeRawUnsafe(`delete from "${t}"`);
  }
  await prisma.$executeRawUnsafe(`delete from "AppSetting" where key like 'guest.%' or key like 'passport.%'`);
});

/** The park's wall-clock now, wearing a UTC label (how show times are stored). */
function ukNow(): Date {
  const parts = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/London', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' }).formatToParts(new Date());
  const get = (t: string) => parts.find((p) => p.type === t)!.value;
  return new Date(`${get('year')}-${get('month')}-${get('day')}T${get('hour')}:${get('minute')}:${get('second')}.000Z`);
}
const today = () => ukNow().toISOString().slice(0, 10);
const mins = (n: number) => new Date(Math.floor(ukNow().getTime() / 60_000) * 60_000 + n * 60_000);

test('group plans: start, read by code (typed loosely), change picks and meeting spot; a wrong code is a 404', { skip }, async () => {
  const g = await groups.create({ date: today(), sessionIds: ['w1:x', 'bad id!'], name: 'The Smiths' });
  assert.match(g.code, /^[A-HJKMNP-Z2-9]{6}$/);
  assert.deepEqual(g.sessionIds, ['w1:x']);
  const read = await groups.get(`${g.code.slice(0, 3).toLowerCase()} ${g.code.slice(3)}`);
  assert.equal(read.name, 'The Smiths');
  const changed = await groups.update(g.code, { sessionIds: ['w1:x', 'w2:x'], meet: { lat: 54.67, lng: -1.68, note: 'by the oak' } });
  assert.deepEqual(changed.sessionIds, ['w1:x', 'w2:x']);
  assert.deepEqual(changed.meet, { lat: 54.67, lng: -1.68, note: 'by the oak' });
  assert.equal((await groups.update(g.code, { meet: null })).meet, null);
  await assert.rejects(groups.get('ZZZZZZ'), (e: any) => e.status === 404);
  await assert.rejects(groups.create({ date: 'tomorrow' }), (e: any) => e.status === 400);
});

test('old group plans are deleted the day after their date', { skip }, async () => {
  await prisma.groupPlan.createMany({ data: [
    { code: 'AAAAA2', date: '2026-11-27' },
    { code: 'AAAAA3', date: '2026-11-29' },
    { code: 'AAAAA4', date: '2026-11-30' },
  ] });
  assert.equal(await guest.deleteOldGroups('2026-11-30'), 1);
  assert.deepEqual((await prisma.groupPlan.findMany({ orderBy: { code: 'asc' } })).map((x: any) => x.code), ['AAAAA3', 'AAAAA4']);
});

test('ratings: one per phone per thing per day (a second one replaces it), staff see averages and comments', { skip }, async () => {
  await prisma.attraction.create({ data: { id: 'a1', slug: 'vikings', name: 'Vikings', category: 'VIKINGS', synopsis: '', durationMins: 20 } });
  const phone = 'abcdef0123456789abcdef0123456789';
  await ratings.rate({ kind: 'attraction', targetId: 'a1', date: today(), deviceId: phone, stars: 2, comment: 'Too cold' });
  await ratings.rate({ kind: 'attraction', targetId: 'a1', date: today(), deviceId: phone, stars: 4, comment: 'Warmed up!' });
  await ratings.rate({ kind: 'attraction', targetId: 'a1', date: today(), deviceId: 'ffffffffffffffffffffffffffffffff', stars: 5 });
  await ratings.rate({ kind: 'visit', date: today(), deviceId: phone, stars: 5, recommend: true });
  await assert.rejects(ratings.rate({ kind: 'attraction', targetId: 'nope', date: today(), deviceId: phone, stars: 3 }), /Unknown show/);
  assert.equal(await prisma.rating.count(), 3);
  assert.ok(!(await prisma.rating.findMany()).some((r: any) => r.deviceKey === phone)); // only a hash is kept
  const report = await guestAdmin.ratings('30');
  const vikings = report.summary.find((s: any) => s.targetId === 'a1');
  assert.equal(vikings.name, 'Vikings');
  assert.equal(vikings.average, 4.5);
  assert.deepEqual(vikings.stars, [0, 0, 0, 1, 1]);
  assert.deepEqual(report.recommend, { yes: 1, answered: 1 });
  const comments = await guestAdmin.comments('30', 'attraction', 'a1');
  assert.deepEqual(comments.map((c: any) => c.comment), ['Warmed up!']);
});

test('a show\'s crowd level goes out live with its start time, and a bad level is refused', { skip }, async () => {
  await prisma.attraction.create({ data: { id: 'a1', slug: 'vikings', name: 'Vikings', category: 'VIKINGS', synopsis: '', durationMins: 20 } });
  const dow = new Date(`${today()}T00:00:00Z`).getUTCDay();
  const w = await prisma.weeklySession.create({ data: { attractionId: 'a1', dayOfWeek: dow, start: '20:00', end: '21:00' } });
  const slot = `${w.id}:${today()}`;
  const [listed] = await schedule.byDate(today());
  assert.equal(listed.id, slot);
  assert.equal(listed.crowd, null);
  const saved = await schedule.updateCrowd(slot, 'filling');
  assert.equal(saved.crowd, 'filling');
  const e = emitted.pop();
  assert.equal(e.payload.crowd, 'filling');
  assert.equal(e.payload.startTime, `${today()}T20:00:00.000Z`);
  assert.notEqual(e.payload.id, slot); // the real id, so phones need the start time to match it
  const [after] = await schedule.byDate(today());
  assert.equal(after.crowd, 'filling');
  await schedule.updateCrowd(slot, null); // the same slot id again lands on the same row
  assert.equal((await prisma.showSession.findMany()).length, 1);
  const { ScheduleController } = await import('../dist/schedule/schedule.controller.js');
  assert.throws(() => new ScheduleController(schedule, prisma).updateCrowd(slot, { crowd: 'packed' }), /crowd must be one of/);
});

test('the bundle carries the help line and the passport (hashes, never codes), and its tag stays put when nothing changed', { skip }, async () => {
  await guest.saveSettings({ helpPhone: '01388 555000', passportEnabled: true, passportReward: 'A badge' });
  const stamp = await guestAdmin.addStamp({ name: 'Longship', emoji: '🛡️' });
  const res = () => {
    const r: any = { headers: {} as Record<string, string>, code: 200 };
    r.status = (n: number) => ((r.code = n), r);
    r.setHeader = (k: string, v: string) => ((r.headers[k] = v), r);
    r.type = () => r;
    r.send = (b: string) => ((r.body = b), r);
    r.end = () => r;
    return r;
  };
  const first = res();
  await sync.bundle(today(), { headers: {} }, first);
  const body = JSON.parse(first.body);
  assert.equal(body.guest.helpPhone, '01388 555000');
  assert.equal(body.passport.reward, 'A badge');
  assert.equal(body.passport.stamps[0].name, 'Longship');
  assert.match(body.passport.stamps[0].hash, /^[0-9a-f]{64}$/);
  assert.ok(!first.body.includes(stamp.code));
  const again = res();
  await sync.bundle(today(), { headers: { 'if-none-match': first.headers.ETag } }, again);
  assert.equal(again.code, 304);
  await guest.saveSettings({ passportEnabled: false });
  const off = res();
  await sync.bundle(today(), { headers: { 'if-none-match': first.headers.ETag } }, off);
  assert.equal(JSON.parse(off.body).passport, null);
});

async function planned(startIn: number, opts: { lat?: number; lng?: number; seen?: number; reminderMins?: number; category?: string; endIn?: number } = {}) {
  await prisma.pointOfInterest.create({ data: { id: 'p1', type: 'ATTRACTION', name: 'Arena', lat: 54.6740, lng: -1.6780 } });
  await prisma.attraction.create({ data: { id: 'a1', slug: 'vikings', name: 'Vikings', category: opts.category ?? 'VIKINGS', synopsis: '', durationMins: 20, poiId: 'p1' } });
  await prisma.user.create({ data: { id: 'u1', email: 'g@example.test', lastLat: opts.lat ?? null, lastLng: opts.lng ?? null, lastSeenAt: opts.seen == null ? null : new Date(Date.now() - opts.seen * 60_000) } });
  const s = await prisma.showSession.create({ data: { attractionId: 'a1', date: new Date(`${today()}T00:00:00Z`), startTime: mins(startIn), endTime: mins(opts.endIn ?? startIn + 30) } });
  await prisma.itinerary.create({ data: { userId: 'u1', date: new Date(`${today()}T00:00:00Z`), items: { create: [{ showSessionId: s.id, order: 0, reminderMins: opts.reminderMins ?? 10 }] } } });
}

test('leave now: a guest far across the park is reminded in time to walk; one close by at the usual time', { skip }, async () => {
  // about 460 m from the arena: a 7-minute walk, so due 12 minutes before (more than the chosen 10)
  await planned(12, { lat: 54.6700, lng: -1.6800, seen: 2 });
  await reminders.reminders();
  assert.equal(pushed.length, 1);
  assert.equal(pushed[0].action, 'SHOW_REMINDER');
  assert.match(pushed[0].fallback.body, /7-minute walk/);
  assert.equal(pushed[0].vars.walk, '7');
  await reminders.reminders();
  assert.equal(pushed.length, 1); // sent once
});

test('leave now: without a recent position, the plain reminder at the chosen time', { skip }, async () => {
  await planned(12, { lat: 54.6700, lng: -1.6800, seen: 60 }); // an hour-old position says nothing
  await reminders.reminders();
  assert.equal(pushed.length, 0); // 12 minutes away, reminder set for 10
  await prisma.showSession.updateMany({ data: { startTime: mins(9), endTime: mins(39) } });
  await reminders.reminders();
  assert.equal(pushed.length, 1);
  assert.match(pushed[0].fallback.body, /Starting at .* 10 min to get there/);
});

test('heading home: after the evening show, once, with the next shuttle', { skip }, async () => {
  await planned(-95, { category: 'EVENING_SHOW', endIn: -3 });
  const late = mins(15).toISOString().slice(11, 16), early = mins(-30).toISOString().slice(11, 16);
  await prisma.shuttleRoute.create({ data: { name: 'Town', active: true, stops: { create: [{ name: 'Main gate', order: 0, times: [early, late] }] } } });
  await reminders.headingHome();
  assert.equal(pushed.length, 1);
  assert.equal(pushed[0].action, 'HEADING_HOME');
  assert.equal(pushed[0].vars.bus, `${late} from Main gate`);
  await reminders.headingHome();
  assert.equal(pushed.length, 1);
});
