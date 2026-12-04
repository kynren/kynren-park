import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';

/**
 * Gift Ticket against a real Postgres: who may give a ticket, what each side is then sent, and taking it back.
 *
 * Skipped unless MIRROR_TEST_DATABASE_URL points at a DISPOSABLE database with the migrations applied (see
 * smeetz-mirror.db.test.ts). Nothing here can reach Smeetz, send mail or push.
 */
const url = process.env.MIRROR_TEST_DATABASE_URL ?? '';
const skip = url ? false : 'no MIRROR_TEST_DATABASE_URL (needs a disposable database)';

let prisma: any;
let gifts: any;
let ids: { booker: string; fam: string; other: string };
const mails: { to: string; subject: string; html: string }[] = [];
const pushes: { users: string[]; title: string }[] = [];
const run = Date.now().toString(36);
const REF = `GIFT-${run}`;
const email = (who: string) => `${who}-${run}@example.org`;
const day = (offset: number) => new Date(Date.UTC(new Date().getUTCFullYear(), new Date().getUTCMonth(), new Date().getUTCDate() + offset));

before(async () => {
  if (skip) return;
  process.env.DATABASE_URL = url;
  const { PrismaService } = await import('../dist/prisma/prisma.service.js');
  const { TicketGiftService } = await import('../dist/smeetz/ticket-gifts.service.js');
  const { toGuestOrder } = await import('../dist/smeetz/order-shape.js');
  prisma = new PrismaService();
  await prisma.$connect();
  const mail = { send: async (to: string, subject: string, html: string) => (mails.push({ to, subject, html }), { sent: true }) };
  const push = { sendToUsers: async (users: string[], title: string) => void pushes.push({ users, title }) };
  const smeetz = { getOrderByReference: async () => null };
  const directory = { seasonEndedAt: async () => null };
  gifts = new TicketGiftService(prisma, mail as any, push as any, smeetz as any, directory as any);

  const make = async (who: string, name: string) => (await prisma.user.create({ data: { email: email(who), name } })).id;
  ids = { booker: await make('booker', 'Jaden <b>'), fam: await make('fam', 'Christine'), other: await make('other', 'Sam') };

  const order = await prisma.smeetzOrder.create({
    data: {
      id: `order-${run}`, reference: REF, status: 'COMPLETED', currency: 'GBP', smeetzCreatedAt: new Date(), smeetzUpdatedAt: new Date(),
      lines: {
        create: [
          { kind: 'TICKET', itemName: 'Day Ticket', priceName: 'Adult', priceValue: 30, barcode: `A${run}`, qrCode: 'qr-a', showDate: day(5), itemStatus: 'VALID' },
          { kind: 'TICKET', itemName: 'Day Ticket', priceName: 'Child', priceValue: 20, barcode: `B${run}`, qrCode: 'qr-b', showDate: day(5), itemStatus: 'VALID' },
          { kind: 'TICKET', itemName: 'Day Ticket', priceName: 'Adult', priceValue: 30, barcode: `OLD${run}`, qrCode: 'qr-old', showDate: day(-3), itemStatus: 'VALID' },
        ],
      },
    },
    include: { lines: true },
  });
  await prisma.emailVerification.create({ data: { userId: ids.booker, email: email('booker'), codeHash: 'x', expiresAt: new Date(), consumedAt: new Date() } });
  await prisma.smeetzLinkedOrder.create({ data: { userId: ids.booker, orderReference: REF, source: 'email', email: email('booker'), snapshot: toGuestOrder(order) as any } });
});

after(async () => {
  if (skip) return;
  await prisma.user.deleteMany({ where: { id: { in: Object.values(ids) } } });
  await prisma.smeetzOrder.deleteMany({ where: { reference: REF } });
  await prisma.$disconnect();
});

const ticketsOf = async (userId: string) => (await gifts.bookingsOf(userId)).flatMap((b: any) => b.order.lines.flatMap((l: any) => l.tickets.map((t: any) => ({ ...t, price: l.priceName, source: b.source, from: b.gift?.from }))));
const give = (who: string, ticket: string, to: string) => gifts.give(who, { reference: REF, ticket, email: to });

test('only the booker can gift, to somebody else, a ticket still to be used', { skip }, async () => {
  await assert.rejects(() => give(ids.fam, `A${run}`, email('other')), /booking was made with/);
  await assert.rejects(() => give(ids.booker, `A${run}`, email('booker').toUpperCase()), /your own email/);
  await assert.rejects(() => give(ids.booker, 'nope', email('fam')), /not in your bookings/);
  await assert.rejects(() => give(ids.booker, `A${run}`, 'junk'), /valid email/);
  await assert.rejects(() => give(ids.booker, `OLD${run}`, email('fam')), /day has passed/);
  assert.equal(mails.length, 0);
});

test('a gifted ticket leaves the booker without its code, and waits until the receiver proves the address', { skip }, async () => {
  const done = await give(ids.booker, `A${run}`, ` ${email('fam').toUpperCase()} `);
  assert.deepEqual([done.claimed, done.to], [false, email('fam')]);
  assert.equal(mails.length, 1);
  assert.equal(mails[0].to, email('fam'));
  assert.ok(!mails[0].html.includes('qr-a') && !mails[0].html.includes(`A${run}`), 'the email carries no code');
  assert.ok(!mails[0].html.includes('<b></b>') && mails[0].html.includes('Jaden &#60;b&#62;'), 'names are not read as HTML');

  const mine = await ticketsOf(ids.booker);
  const adult = mine.find((t: any) => t.gift);
  assert.deepEqual([adult.barcode, adult.qr, adult.gift.to, adult.gift.claimed], [null, null, email('fam'), false]);
  assert.equal(adult.gift.id, done.id);
  assert.equal(mine.find((t: any) => t.price === 'Child').qr, 'qr-b', 'the others are untouched');
  assert.ok(!JSON.stringify(await gifts.bookingsOf(ids.booker)).includes('qr-a'));

  assert.deepEqual(await ticketsOf(ids.fam), [], 'nothing before the address is proved');
  assert.deepEqual(await gifts.waiting(ids.fam), { waiting: 1, email: email('fam') });
  await assert.rejects(() => give(ids.booker, `A${run}`, email('other')), /already gifted/);

  await prisma.emailVerification.create({ data: { userId: ids.fam, email: email('fam'), codeHash: 'x', expiresAt: new Date(), consumedAt: new Date() } });
  assert.equal(await gifts.claim(ids.fam, email('fam')), 1);
  const theirs = await ticketsOf(ids.fam);
  assert.equal(theirs.length, 1, 'only the gifted ticket, nothing else of the order');
  assert.deepEqual([theirs[0].qr, theirs[0].source, theirs[0].from], ['qr-a', 'gift', 'Jaden <b>']);
  const received = await gifts.bookingsOf(ids.fam);
  assert.equal(received[0].order.valueTotal, 0, 'what was paid is not passed on');
  assert.ok(!JSON.stringify(received).includes(REF), 'the booking reference is not passed on');
  assert.equal((await ticketsOf(ids.booker)).find((t: any) => t.gift).gift.to, 'Christine');
});

test('the receiver cannot pass it on or take it back; the booker can, and the code returns', { skip }, async () => {
  const gift = (await prisma.ticketGift.findFirst({ where: { orderReference: REF, barcode: `A${run}` } }))!;
  await assert.rejects(() => give(ids.fam, `A${run}`, email('other')), /booking was made with/);
  await assert.rejects(() => gifts.takeBack(ids.fam, gift.id), /not one of yours/);
  pushes.length = 0;
  await gifts.takeBack(ids.booker, gift.id);
  assert.deepEqual(pushes.map((p) => p.users), [[ids.fam]]);
  assert.deepEqual(await ticketsOf(ids.fam), []);
  assert.ok((await ticketsOf(ids.booker)).some((t: any) => t.qr === 'qr-a'));
});

test('someone who has already proved the address gets it at once; a cancelled ticket goes from both', { skip }, async () => {
  const done = await give(ids.booker, `A${run}`, email('fam'));
  assert.deepEqual([done.claimed, done.to], [true, 'Christine']);
  assert.equal((await ticketsOf(ids.fam)).length, 1);
  await prisma.smeetzOrderLine.updateMany({ where: { barcode: `A${run}` }, data: { itemStatus: 'CANCELLED' } });
  assert.deepEqual(await ticketsOf(ids.fam), []);
  await prisma.smeetzOrderLine.updateMany({ where: { barcode: `A${run}` }, data: { itemStatus: 'VALID' } });
});

test('one ticket can only be sent so many times', { skip }, async () => {
  let refused = '';
  for (let i = 0; i < 8 && !refused; i++) {
    const gift = (await prisma.ticketGift.findFirst({ where: { orderReference: REF, barcode: `A${run}` } }))!;
    if (!gift.revokedAt) await gifts.takeBack(ids.booker, gift.id);
    await give(ids.booker, `A${run}`, email('fam')).catch((e: Error) => (refused = e.message));
  }
  assert.match(refused, /too many times/);
});

test('a giver who no longer holds the booking has nothing to give', { skip }, async () => {
  await give(ids.booker, `B${run}`, email('fam'));
  assert.equal((await ticketsOf(ids.fam)).length, 1);
  await prisma.smeetzLinkedOrder.deleteMany({ where: { userId: ids.booker } });
  assert.deepEqual(await ticketsOf(ids.fam), []);
});
