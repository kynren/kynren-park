import { test } from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, createVerify, createHash } from 'node:crypto';
import { inflateSync } from 'node:zlib';
import forge from 'node-forge';
// The compiled code: run `nest build` first (the npm script does).
import {
  reminderLead, reminderDue, reminderText, freshPosition, showEnd, headingHomeDue, nextShuttle, headingHomeText,
} from '../dist/itinerary/leave-time.js';
import { walkMinutes, groundOfMapFrame, metresBetween, PARK_BOUNDS } from '@kynren/shared';
import {
  cleanSettings, settingsFromRows, newStampCode, stampHash, newGroupCode, normaliseGroupCode, cleanSessionIds, cleanMeet,
  groupExpired, cleanRating, deviceKeyOf, summarise,
} from '../dist/guest/guest.logic.js';
import {
  walletConfig, findTicket, googleSaveUrl, passJson, zipStore, crc32, solidPng, manifestOf, walletId,
} from '../dist/wallet/wallet.logic.js';
import { buildPkpass } from '../dist/wallet/apple-pass.js';
import { sessionEvent } from '../dist/schedule/schedule.service.js';

const at = (hhmm: string) => new Date(`2026-11-30T${hhmm}:00.000Z`); // park wall-clock digits wearing a UTC label

// ---------------------------------------------------------------- 1. leave now

test('a walk sets the reminder time: walk plus 5 minutes, never earlier than 45, never later than the guest chose', () => {
  assert.equal(reminderLead(20, null), 20);
  assert.equal(reminderLead(20, 8), 20); // a short walk: the chosen 20 minutes still wins
  assert.equal(reminderLead(10, 18), 23);
  assert.equal(reminderLead(10, 90), 45);
  assert.equal(reminderDue(23, 10, 18), true);
  assert.equal(reminderDue(24, 10, 18), false);
  assert.equal(reminderDue(-11, 10, null), false); // too late to be useful
});

test('the reminder says how far it is and when to leave', () => {
  const later = reminderText('Vikings', at('20:00'), at('19:30'), 20, 12);
  assert.equal(later.title, 'Vikings at 20:00');
  assert.match(later.body, /12-minute walk .* Leave by 19:48\./);
  assert.equal(later.leaveBy, '19:48');
  const now = reminderText('Vikings', at('20:00'), at('19:50'), 20, 12);
  assert.match(now.title, /^Time to go/);
  assert.match(now.body, /Leave now/);
  const plain = reminderText('Vikings', at('20:00'), at('19:40'), 20, null);
  assert.equal(plain.body, 'Starting at 20:00 — 20 min to get there.');
});

test('only a recent position counts, and only a guest in the park gets a walking time', () => {
  const now = new Date('2026-11-30T12:00:00Z');
  assert.deepEqual(freshPosition({ lat: 54.67, lng: -1.68, at: new Date('2026-11-30T11:45:00Z') }, now), { lat: 54.67, lng: -1.68 });
  assert.equal(freshPosition({ lat: 54.67, lng: -1.68, at: new Date('2026-11-30T11:30:00Z') }, now), null);
  assert.equal(freshPosition({ lat: null, lng: -1.68, at: now }, now), null);
  const gate = { lat: 54.6700, lng: -1.6800 }, arena = { lat: 54.6740, lng: -1.6780 };
  const m = metresBetween(gate, arena);
  assert.ok(m > 400 && m < 500, `${m}`);
  assert.equal(walkMinutes(gate, arena), Math.round((m * 1.25) / 80)); // the app's own numbers
  assert.equal(walkMinutes({ lat: 54.9, lng: -1.6 }, arena), null); // in Newcastle
  assert.deepEqual(groundOfMapFrame(null, arena), arena);
  assert.ok(PARK_BOUNDS.minLat < arena.lat && arena.lat < PARK_BOUNDS.maxLat);
});

// ---------------------------------------------------------------- 2. live show status

test('a live change carries the show and its start time, so phones holding an older id still match it', () => {
  const e = sessionEvent({ id: 'real1', attractionId: 'a1', startTime: at('20:00'), status: 'SCHEDULED', revisedStart: null, note: null, crowd: 'filling', crowdAt: at('19:30'), updatedAt: at('19:30') });
  assert.equal(e.startTime, '2026-11-30T20:00:00.000Z');
  assert.equal(e.crowd, 'filling');
  assert.equal(e.attractionId, 'a1');
});

// ---------------------------------------------------------------- 4. heading home

test('heading home: after the (possibly delayed) end, with the next shuttle', () => {
  const end = showEnd({ startTime: at('20:00'), endTime: at('21:30'), revisedStart: at('20:15') });
  assert.equal(end.toISOString(), at('21:45').toISOString());
  assert.equal(headingHomeDue(end, at('21:40')), false);
  assert.equal(headingHomeDue(end, at('21:44')), true);
  assert.equal(headingHomeDue(end, at('22:20')), false);
  const routes = [{ name: 'Town', stops: [{ name: 'Main gate', times: ['21:30', '22:05', 'bad'] }, { name: 'Car park B', times: ['21:50'] }] }];
  assert.deepEqual(nextShuttle(routes, '21:45'), { time: '21:50', stop: 'Car park B', route: 'Town' });
  assert.equal(nextShuttle(routes, '23:00'), null);
  assert.match(headingHomeText('Kynren', { time: '21:50', stop: 'Car park B' }).body, /Car park B at 21:50/);
  assert.match(headingHomeText('Kynren', null).body, /car park/);
});

// ---------------------------------------------------------------- 5. passport

test('stamp codes are random and hard to guess; the app only ever sees their hash', () => {
  const codes = new Set(Array.from({ length: 200 }, newStampCode));
  assert.equal(codes.size, 200);
  for (const c of codes) assert.match(c, /^[A-HJ-NP-Z2-9]{10}$/);
  assert.equal(stampHash('abcdef2345'), stampHash(' ABCDEF2345 '));
  assert.equal(stampHash('ABCDEF2345'), createHash('sha256').update('kynren-stamp:ABCDEF2345').digest('hex'));
});

test('guest settings: defaults, clean values, and a bad phone number refused', () => {
  assert.deepEqual(settingsFromRows([]), { helpPhone: '', helpText: '', passportEnabled: false, passportTitle: 'Storied Lands passport', passportReward: '' });
  assert.equal(settingsFromRows([{ key: 'passport.enabled', value: 'true' }]).passportEnabled, true);
  assert.deepEqual(cleanSettings({ helpPhone: ' +44 (0)1388 123456 ', passportEnabled: true }), { helpPhone: '+44 (0)1388 123456', passportEnabled: true });
  assert.throws(() => cleanSettings({ helpPhone: 'call us!' }), /digits/);
});

// ---------------------------------------------------------------- 6. group plans

test('group codes are easy to read aloud, and typed codes are tidied', () => {
  for (let i = 0; i < 100; i++) assert.match(newGroupCode(), /^[A-HJKMNP-Z2-9]{6}$/);
  assert.equal(normaliseGroupCode(' ab3-k7m '), 'AB3K7M');
  assert.equal(normaliseGroupCode('AB3K7'), null);
  assert.deepEqual(cleanSessionIds(['w1:2026-11-30', 'bad id!', 'w1:2026-11-30', 5]), ['w1:2026-11-30']);
  assert.deepEqual(cleanMeet({ lat: 54.67, lng: -1.68, note: ' by the oak ' }), { meetLat: 54.67, meetLng: -1.68, meetNote: 'by the oak' });
  assert.deepEqual(cleanMeet(null), { meetLat: null, meetLng: null, meetNote: null });
  assert.throws(() => cleanMeet({ lat: 'x' }), /position/);
  assert.equal(groupExpired('2026-11-29', '2026-11-30'), false);
  assert.equal(groupExpired('2026-11-28', '2026-11-30'), true);
});

// ---------------------------------------------------------------- 10. ratings

test('ratings: checked, tied to no person, and summed up for staff', () => {
  const ok = cleanRating({ kind: 'attraction', targetId: 'a1', date: '2026-11-30', deviceId: 'abcdef0123456789abcd', stars: 4, comment: ' Loved it ' }, '2026-11-30');
  assert.equal(ok.deviceKey, deviceKeyOf('abcdef0123456789abcd'));
  assert.notEqual(ok.deviceKey, 'abcdef0123456789abcd');
  assert.equal(ok.comment, 'Loved it');
  assert.equal(ok.recommend, null);
  const visit = cleanRating({ kind: 'visit', targetId: 'x', date: '2026-11-28', deviceId: 'abcdef0123456789abcd', stars: 5, recommend: true }, '2026-11-30');
  assert.equal(visit.targetId, '');
  assert.equal(visit.recommend, true);
  assert.throws(() => cleanRating({ ...ok, deviceId: 'abcdef0123456789abcd', stars: 6 }, '2026-11-30'), /1 to 5/);
  assert.throws(() => cleanRating({ kind: 'visit', date: '2026-12-01', deviceId: 'abcdef0123456789abcd', stars: 3 }, '2026-11-30'), /3 days/);
  assert.throws(() => cleanRating({ kind: 'visit', date: '2026-11-20', deviceId: 'abcdef0123456789abcd', stars: 3 }, '2026-11-30'), /3 days/);
  assert.throws(() => cleanRating({ kind: 'shop', date: '2026-11-30', deviceId: 'abcdef0123456789abcd', stars: 3 }, '2026-11-30'), /Unknown/);
  const s = summarise([
    { kind: 'attraction', targetId: 'a1', stars: 5, comment: 'x' },
    { kind: 'attraction', targetId: 'a1', stars: 4, comment: null },
    { kind: 'attraction', targetId: 'a1', stars: 2, comment: null },
  ]);
  assert.deepEqual(s, [{ kind: 'attraction', targetId: 'a1', count: 3, average: 3.7, stars: [0, 1, 0, 1, 1], comments: 1 }]);
});

// ---------------------------------------------------------------- 11. wallet

const order = {
  reference: 'KYN-123',
  order: {
    nights: ['2026-12-05'],
    lines: [
      { kind: 'TICKET', name: 'Kynren', priceName: 'Adult', tickets: [
        { barcode: 'B1', qr: 'QR-PAYLOAD-1', holder: 'Sam Guest', night: '2026-12-05', status: 'VALID' },
        { barcode: 'B2', qr: null, holder: null, status: 'CANCELLED' },
      ] },
      { kind: 'RETAIL', name: 'Parking', tickets: [] },
    ],
  },
};

test('wallet: off until every setting is there; a ticket is only found in the guest\'s own booking', () => {
  assert.deepEqual(walletConfig({}), { apple: null, google: null, orgName: 'Kynren – The Storied Lands' });
  assert.equal(walletConfig({ GOOGLE_WALLET_ISSUER_ID: '1', GOOGLE_WALLET_SERVICE_ACCOUNT: 'x@y' }).google, null); // no key
  const t = findTicket([order], 'KYN-123', 'B1')!;
  assert.deepEqual(t, { reference: 'KYN-123', barcode: 'B1', code: 'QR-PAYLOAD-1', title: 'Kynren', priceName: 'Adult', night: '2026-12-05', holder: 'Sam Guest' });
  assert.equal(findTicket([order], 'KYN-123', 'B2'), null); // cancelled
  assert.equal(findTicket([order], 'OTHER', 'B1'), null);
  assert.equal(walletId(t), walletId({ ...t }));
});

test('Google Wallet: a save link signed with the park\'s key, holding the ticket\'s QR', () => {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const keyPem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
  const cfg = walletConfig({ GOOGLE_WALLET_ISSUER_ID: '3388000000012345', GOOGLE_WALLET_SERVICE_ACCOUNT: 'wallet@park.iam.gserviceaccount.com', GOOGLE_WALLET_PRIVATE_KEY: Buffer.from(keyPem).toString('base64') });
  const url = googleSaveUrl(cfg.google!, findTicket([order], 'KYN-123', 'B1')!, cfg.orgName);
  assert.match(url, /^https:\/\/pay\.google\.com\/gp\/v\/save\//);
  const [h, b, sig] = url.split('/').pop()!.split('.');
  const verify = createVerify('RSA-SHA256').update(`${h}.${b}`);
  assert.ok(verify.verify(publicKey, Buffer.from(sig.replace(/-/g, '+').replace(/_/g, '/'), 'base64')));
  const claims = JSON.parse(Buffer.from(b.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString());
  const obj = claims.payload.eventTicketObjects[0];
  assert.equal(claims.typ, 'savetowallet');
  assert.equal(obj.barcode.value, 'QR-PAYLOAD-1');
  assert.equal(obj.ticketHolderName, 'Sam Guest');
  assert.ok(obj.id.startsWith('3388000000012345.'));
});

function selfSigned(cn: string) {
  const keys = forge.pki.rsa.generateKeyPair(1024);
  const cert = forge.pki.createCertificate();
  cert.publicKey = keys.publicKey;
  cert.serialNumber = '01';
  cert.validity.notBefore = new Date(Date.now() - 86_400_000);
  cert.validity.notAfter = new Date(Date.now() + 86_400_000);
  cert.setSubject([{ name: 'commonName', value: cn }]);
  cert.setIssuer([{ name: 'commonName', value: cn }]);
  cert.sign(keys.privateKey, forge.md.sha256.create());
  return { cert: forge.pki.certificateToPem(cert), key: forge.pki.privateKeyToPem(keys.privateKey) };
}

/** Reads a stored zip back: name -> bytes. */
function unzip(buf: Buffer): Record<string, Buffer> {
  const out: Record<string, Buffer> = {};
  let p = 0;
  while (buf.readUInt32LE(p) === 0x04034b50) {
    const size = buf.readUInt32LE(p + 18), nameLen = buf.readUInt16LE(p + 26), extra = buf.readUInt16LE(p + 28);
    const name = buf.subarray(p + 30, p + 30 + nameLen).toString();
    const data = buf.subarray(p + 30 + nameLen + extra, p + 30 + nameLen + extra + size);
    assert.equal(crc32(Buffer.from(data)), buf.readUInt32LE(p + 14), `crc of ${name}`);
    out[name] = Buffer.from(data);
    p += 30 + nameLen + extra + size;
  }
  return out;
}

test('Apple Wallet: a .pkpass with the ticket, a manifest of every file, and a signature over the manifest', () => {
  const pass = selfSigned('Pass Type ID: pass.com.kynren.test'), wwdr = selfSigned('Test WWDR');
  const cfg = walletConfig({
    APPLE_PASS_TYPE_ID: 'pass.com.kynren.test', APPLE_TEAM_ID: 'TEAM123456',
    APPLE_PASS_CERT: pass.cert, APPLE_PASS_KEY: Buffer.from(pass.key).toString('base64'), APPLE_WWDR_CERT: wwdr.cert,
  });
  assert.ok(cfg.apple);
  const t = findTicket([order], 'KYN-123', 'B1')!;
  const files = unzip(buildPkpass(cfg.apple!, t, cfg.orgName, { lat: 54.67, lng: -1.68 }));
  assert.deepEqual(Object.keys(files).sort(), ['icon.png', 'icon@2x.png', 'icon@3x.png', 'manifest.json', 'pass.json', 'signature']);
  const pj = JSON.parse(files['pass.json'].toString());
  assert.equal(pj.barcodes[0].message, 'QR-PAYLOAD-1');
  assert.equal(pj.passTypeIdentifier, 'pass.com.kynren.test');
  assert.equal(pj.eventTicket.primaryFields[0].value, 'Kynren');
  const manifest = JSON.parse(files['manifest.json'].toString());
  for (const name of ['pass.json', 'icon.png', 'icon@2x.png', 'icon@3x.png']) {
    assert.equal(manifest[name], createHash('sha1').update(files[name]).digest('hex'));
  }
  const p7 = forge.pkcs7.messageFromAsn1(forge.asn1.fromDer(files.signature.toString('binary'))) as any;
  assert.equal(p7.certificates.length, 2);
  assert.deepEqual(passJson(cfg.apple!, t, 'X', { lat: 1, lng: 2 }).locations[0].latitude, 1);
  assert.equal(manifestOf({ a: Buffer.from('x') }).toString(), JSON.stringify({ a: createHash('sha1').update('x').digest('hex') }));
});

test('the built-in pictures are real PNGs, and the zip is a real zip', () => {
  const png = solidPng(4, [27, 43, 75]);
  assert.deepEqual([...png.subarray(0, 8)], [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  const idatLen = png.readUInt32BE(33);
  const raw = inflateSync(png.subarray(41, 41 + idatLen));
  assert.equal(raw.length, 4 * (1 + 4 * 3));
  assert.equal(crc32(Buffer.from('123456789')), 0xcbf43926); // the standard check value
  const z = zipStore({ 'a.txt': Buffer.from('hello') });
  assert.equal(unzip(z)['a.txt'].toString(), 'hello');
});
