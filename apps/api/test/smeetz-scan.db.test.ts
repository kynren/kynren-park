import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';

/**
 * Scanning a ticket against a real Postgres: your own booking is added at once; anybody else's needs the code that is
 * emailed to whoever booked it.
 *
 * Skipped unless MIRROR_TEST_DATABASE_URL points at a DISPOSABLE database with the migrations applied (see
 * smeetz-mirror.db.test.ts). Nothing here can reach Smeetz or send mail.
 */
const url = process.env.MIRROR_TEST_DATABASE_URL ?? '';
const skip = url ? false : 'no MIRROR_TEST_DATABASE_URL (needs a disposable database)';

let prisma: any;
let scanner: any;
const mails: { to: string; subject: string; html: string }[] = [];
let mailWorks = true;
let ids: { booker: string; other: string; fresh: string; friend: string; owner: string };
let max = 0;
const run = Date.now().toString(36);
const REF = `SCAN${run}`.slice(0, 16);
const THEIRS = `THRS${run}`.slice(0, 16);
const email = (who: string) => `${who}-${run}@example.org`;
const code = (n: string) => `${n}${run}`;

before(async () => {
  if (skip) return;
  process.env.DATABASE_URL = url;
  const { PrismaService } = await import('../dist/prisma/prisma.service.js');
  const { SmeetzEmailLinkService, MAX_SCANS_PER_USER_PER_HOUR } = await import('../dist/smeetz/smeetz-email-link.service.js');
  const { SmeetzOrderDirectory } = await import('../dist/smeetz/order-directory.service.js');
  max = MAX_SCANS_PER_USER_PER_HOUR;
  prisma = new PrismaService();
  await prisma.$connect();
  const smeetz = { get: async () => ({ ok: false }) };
  const directory = new SmeetzOrderDirectory(prisma, smeetz as any);
  const mail = { send: async (to: string, subject: string, html: string) => (mails.push({ to, subject, html }), { sent: mailWorks }) };
  scanner = new SmeetzEmailLinkService(prisma, mail as any, directory, { claim: async () => 0 } as any);

  const make = async (who: string) => (await prisma.user.create({ data: { email: email(who), name: who } })).id;
  ids = { booker: await make('booker'), other: await make('other'), fresh: await make('fresh'), friend: await make('friend'), owner: await make('owner') };
  const order = async (id: string, reference: string, buyer: string, tickets: [string, string][]) => {
    await prisma.smeetzOrder.create({
      data: {
        id, reference, status: 'COMPLETED', currency: 'GBP', smeetzCreatedAt: new Date(), smeetzUpdatedAt: new Date(),
        lines: { create: tickets.map(([barcode, qrCode]) => ({ kind: 'TICKET', itemName: 'Day Ticket', priceName: 'Adult', priceValue: 30, barcode, qrCode, itemStatus: 'VALID' })) },
      },
    });
    await prisma.smeetzBuyer.create({ data: { orderId: id, email: buyer, readAt: new Date() } });
  };
  await order(`scan-${run}`, REF, email('booker'), [[code('A'), code('qr-a')], [code('B'), code('qr-b')]]);
  await order(`scan2-${run}`, THEIRS, email('other'), [[code('C'), code('qr-c')]]);
  // bought with the address of an account that has not proved it yet
  await order(`scan3-${run}`, `OWN${run}`.slice(0, 16), email('owner'), [[code('D'), code('qr-d')]]);
  for (const who of ['booker', 'other'] as const) {
    await prisma.emailVerification.create({ data: { userId: ids[who], email: email(who), codeHash: 'x', expiresAt: new Date(), consumedAt: new Date() } });
  }
});

after(async () => {
  if (skip) return;
  await prisma.user.deleteMany({ where: { id: { in: Object.values(ids) } } });
  await prisma.smeetzBuyer.deleteMany({ where: { orderId: { in: [`scan-${run}`, `scan2-${run}`, `scan3-${run}`] } } });
  await prisma.smeetzOrder.deleteMany({ where: { reference: { in: [REF, THEIRS, `OWN${run}`.slice(0, 16)] } } });
  await prisma.$disconnect();
});

const linked = async (userId: string) => (await prisma.smeetzLinkedOrder.findMany({ where: { userId } })).map((l: any) => [l.orderReference, l.source]);
const reason = async (userId: string, scanned: string) => scanner.addByScan(userId, scanned).then(() => 'added', (e: any) => e.message);

test('a ticket of your own booking, by barcode, QR code or reference, adds the booking once', { skip }, async () => {
  assert.deepEqual(await scanner.addByScan(ids.booker, ` ${code('B')} `), { added: true });
  assert.deepEqual(await linked(ids.booker), [[REF, 'email']]);
  assert.deepEqual(await scanner.addByScan(ids.booker, code('qr-a')), { added: false });
  assert.deepEqual(await scanner.addByScan(ids.booker, REF), { added: false });
  assert.notEqual(REF.toLowerCase(), REF);
  assert.match(await reason(ids.booker, REF.toLowerCase()), /can’t find/, 'references are case-sensitive');
});

const sentCode = () => mails.at(-1)!.html.match(/>(\d{6})</)![1]!;
const proved = async (userId: string) => (await scanner.verifiedEmails(userId)).sort();

test('somebody else’s ticket sends a code to whoever booked, and adds nothing until it is given', { skip }, async () => {
  const before = mails.length;
  const first = await scanner.addByScan(ids.friend, code('C'));
  assert.equal(first.added, false);
  assert.equal(first.confirm.own, false);
  assert.match(first.confirm.sentTo, /^o•••@e•••\.org$/);
  assert.equal(mails.length, before + 1);
  assert.equal(mails.at(-1)!.to, email('other'));
  assert.match(mails.at(-1)!.html, /friend/);
  assert.equal(mails.at(-1)!.subject.includes(sentCode()), false, 'the code is not on show in the subject');
  assert.deepEqual(await linked(ids.friend), []);

  // scanning again straight away sends no second email, and the same request stands
  assert.equal((await scanner.addByScan(ids.friend, code('qr-c'))).confirm.request, first.confirm.request);
  assert.equal(mails.length, before + 1);

  const good = sentCode();
  const wrong = good === '000000' ? '000001' : '000000';
  await assert.rejects(scanner.confirmShare(ids.friend, first.confirm.request, wrong), /not right/);
  await assert.rejects(scanner.confirmShare(ids.booker, first.confirm.request, good), /expired/, 'another account cannot use it');
  assert.deepEqual(await scanner.confirmShare(ids.friend, first.confirm.request, good), { added: true });
  assert.deepEqual(await linked(ids.friend), [[THEIRS, 'shared']]);
  await assert.rejects(scanner.confirmShare(ids.friend, first.confirm.request, good), /expired/, 'used once');
  // it shares that booking only: it proves nothing about the booker's address
  assert.deepEqual(await proved(ids.friend), []);
  const row = await prisma.smeetzLinkedOrder.findFirst({ where: { userId: ids.friend } });
  assert.equal(row.email, null);
  assert.deepEqual(await scanner.addByScan(ids.friend, THEIRS), { added: false });
});

test('a code that went to the guest’s own address proves it, as Find my bookings would', { skip }, async () => {
  const answer = await scanner.addByScan(ids.owner, code('D'));
  assert.equal(answer.confirm.own, true);
  await scanner.confirmShare(ids.owner, answer.confirm.request, sentCode());
  assert.deepEqual(await proved(ids.owner), [email('owner')]);
  assert.equal((await linked(ids.owner))[0][1], 'email');
});

test('a made-up number sends nothing; older apps get no code; a failed email can be tried again', { skip }, async () => {
  const before = mails.length;
  assert.match(await reason(ids.fresh, '0000000000'), /can’t find a booking/);
  await assert.rejects(scanner.addByScan(ids.fresh, code('A'), { offer: false }), /isn’t in a booking made with your email/);
  assert.equal(mails.length, before);
  mailWorks = false;
  assert.match(await reason(ids.fresh, code('A')), /couldn’t send the email/);
  mailWorks = true;
  assert.ok((await scanner.addByScan(ids.fresh, code('A'))).confirm.request);
  assert.equal(mails.length, before + 2);
  assert.deepEqual(await linked(ids.fresh), []);
});

test('scanning is limited by the hour', { skip }, async () => {
  for (let i = 0; i < max; i++) await reason(ids.other, `${1_000_000_000 + i}`);
  assert.match(await reason(ids.other, code('C')), /Too many tries/);
});
