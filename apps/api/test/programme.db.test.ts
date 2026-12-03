import { test, before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';

/**
 * The weekly programme and special days against a real Postgres.
 *
 * Skipped unless MIRROR_TEST_DATABASE_URL points at a DISPOSABLE database with the migrations applied (see
 * smeetz-mirror.db.test.ts). It deletes everything in the tables it uses.
 */
const url = process.env.MIRROR_TEST_DATABASE_URL ?? '';
const skip = url ? false : 'no MIRROR_TEST_DATABASE_URL (needs a disposable database)';

let prisma: any, programme: any, schedule: any;
let birds: any, maze: any;

before(async () => {
  if (skip) return;
  process.env.DATABASE_URL = url;
  const db = await import('@kynren/db');
  prisma = new db.PrismaClient({ adapter: db.createAdapter() });
  const { ProgrammeService } = await import('../dist/admin/programme.service.js');
  const { ScheduleService } = await import('../dist/schedule/schedule.service.js');
  programme = new ProgrammeService(prisma);
  schedule = new ScheduleService(prisma, { emit: () => undefined } as any, {} as any);
});
after(async () => {
  if (prisma) await prisma.$disconnect();
});
beforeEach(async () => {
  if (skip) return;
  for (const t of ['ItineraryItem', 'ShowSession', 'DaySlot', 'SpecialDay', 'WeeklySession', 'Favorite', 'Attraction']) await prisma.$executeRawUnsafe(`delete from "${t}"`);
  birds = await prisma.attraction.create({ data: { slug: 'birds', name: 'Birds', synopsis: '', durationMins: 30, category: 'OTHER' } });
  maze = await prisma.attraction.create({ data: { slug: 'maze', name: 'Maze', synopsis: '', durationMins: 30, category: 'OTHER' } });
});

// Mondays far enough ahead to count as "from today on"
const MON = '2099-06-01';
const NEXT_MON = '2099-06-08';
const times = async (date: string) =>
  (await schedule.byDate(date)).map((s: any) => `${s.attraction.name} ${s.startTime.toISOString().slice(11, 16)}-${s.endTime.toISOString().slice(11, 16)}${s.status === 'SCHEDULED' ? '' : ` ${s.status}`}`).sort();
const weekly = async (day: number) => (await prisma.weeklySession.findMany({ where: { dayOfWeek: day }, orderBy: { start: 'asc' } })).map((w: any) => `${w.start}-${w.end}`);

test('adding a show a day already has updates it instead of listing it twice', { skip }, async () => {
  await programme.addWeekly({ attractionId: birds.id, days: [1], start: '10:00', end: '10:30' });
  const r = await programme.addWeekly({ attractionId: birds.id, days: [1, 2, 3], start: '10:00', end: '11:00' });
  assert.deepEqual(r, { created: 2, updated: 1 });
  for (const d of [1, 2, 3]) assert.deepEqual(await weekly(d), ['10:00-11:00']);
  await assert.rejects(programme.addWeekly({ attractionId: birds.id, days: [1], start: '12:00', end: '11:00' }), /end after/);
});

test('editing with days ticked makes exactly those days have the new times', { skip }, async () => {
  await programme.addWeekly({ attractionId: birds.id, days: [1, 2], start: '10:00', end: '10:30' });
  const mon = await prisma.weeklySession.findFirst({ where: { dayOfWeek: 1 } });
  const r = await programme.editWeekly(mon.id, { start: '10:15', end: '10:45', days: [1, 4] });
  assert.deepEqual(r, { created: 1, updated: 1, removed: 1 });
  assert.deepEqual([await weekly(1), await weekly(2), await weekly(4)], [['10:15-10:45'], [], ['10:15-10:45']]);
});

test('copying a day gives other days exactly its programme, and repeats can be removed', { skip }, async () => {
  for (const [day, a, start, end] of [[1, birds, '10:00', '10:30'], [1, maze, '12:00', '12:30'], [2, maze, '15:00', '15:30'], [2, birds, '10:00', '13:00'], [2, birds, '10:00', '13:30']] as const) {
    await prisma.weeklySession.create({ data: { dayOfWeek: day, attractionId: a.id, start, end } });
  }
  assert.deepEqual(await programme.removeRepeats({}), { removed: 1 });
  assert.deepEqual(await weekly(2), ['10:00-13:30', '15:00-15:30']);
  await programme.copyDay({ from: 1, to: [2, 3, 1] });
  for (const d of [1, 2, 3]) assert.deepEqual(await weekly(d), ['10:00-10:30', '12:00-12:30']);
});

test('a special date has its own shows; other weeks keep the usual ones', { skip }, async () => {
  await programme.addWeekly({ attractionId: birds.id, days: [1], start: '10:00', end: '10:30' });
  // something already happened to the usual show on that date
  const usual = (await schedule.byDate(MON))[0];
  await schedule.updateCrowd(usual.id, 'filling');
  await programme.makeSpecial({ date: MON, from: 'empty', label: 'Gala' });
  assert.deepEqual(await times(MON), []);
  await programme.addSlot(MON, { attractionId: maze.id, start: '18:00', end: '19:00' });
  await programme.addSlot(MON, { attractionId: maze.id, start: '18:00', end: '19:30' });
  assert.deepEqual(await times(MON), ['Maze 18:00-19:30']);
  assert.deepEqual(await times(NEXT_MON), ['Birds 10:00-10:30']);

  // a live change on a special show, then a retime: still one line
  const live = (await schedule.byDate(MON))[0];
  await schedule.updateCrowd(live.id, 'few-left');
  const slot = (await programme.specialDay(MON)).slots[0];
  await programme.editSlot(slot.id, { start: '18:30', end: '19:30' });
  assert.deepEqual(await times(MON), ['Maze 18:30-19:30']);

  await programme.removeSpecial(MON);
  assert.deepEqual(await times(MON), ['Birds 10:00-10:30']);
});

test('a special date can start from the usual shows', { skip }, async () => {
  await programme.addWeekly({ attractionId: birds.id, days: [1], start: '10:00', end: '10:30' });
  const made = await programme.makeSpecial({ date: MON });
  assert.deepEqual(made.slots.map((s: any) => s.start), ['10:00']);
  await assert.rejects(programme.makeSpecial({ date: MON }), /already/);
  await programme.removeSlot(made.slots[0].id);
  assert.deepEqual(await times(MON), []); // removed on this date only
  assert.deepEqual(await times(NEXT_MON), ['Birds 10:00-10:30']);
});

test('a date that already had something happen follows when the weekly show moves or goes', { skip }, async () => {
  await programme.addWeekly({ attractionId: birds.id, days: [1], start: '10:00', end: '10:30' });
  await schedule.updateCrowd((await schedule.byDate(MON))[0].id, 'filling');
  const row = await prisma.weeklySession.findFirst({});
  await programme.editWeekly(row.id, { start: '11:00', end: '11:30', days: [1] });
  assert.deepEqual(await times(MON), ['Birds 11:00-11:30']);
  await programme.removeWeekly(row.id);
  assert.deepEqual(await times(MON), []);
});
