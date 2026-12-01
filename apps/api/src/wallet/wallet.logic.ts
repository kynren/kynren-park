import { createHash, createSign } from 'node:crypto';
import { deflateSync } from 'node:zlib';

/**
 * Tickets in Apple Wallet and Google Wallet. Both need the park's own signing accounts; until those are on the server
 * (see walletConfig) the app does not offer them. The ticket is looked up in the guest's own linked bookings, the same way
 * the app builds its ticket list (apps/mobile_flutter/lib/core/tickets.dart), so a guest can only add their own tickets.
 */

// ---------------------------------------------------------------- configuration

export interface AppleWalletConfig {
  passTypeId: string; // pass.com.kynren.tickets
  teamId: string;
  certPem: string; // the Pass Type ID certificate
  keyPem: string; // its private key
  keyPassphrase: string | null;
  wwdrPem: string; // Apple's WWDR intermediate certificate
}
export interface GoogleWalletConfig {
  issuerId: string;
  serviceAccountEmail: string;
  privateKeyPem: string;
}
export interface WalletConfig { apple: AppleWalletConfig | null; google: GoogleWalletConfig | null; orgName: string }

const pem = (v: string | undefined): string | null => {
  if (!v) return null;
  const text = v.includes('-----BEGIN') ? v : Buffer.from(v, 'base64').toString('utf8');
  return text.includes('-----BEGIN') ? text : null;
};

/** Reads the wallet settings from the environment. Each wallet is on only when everything it needs is there. */
export function walletConfig(env: Record<string, string | undefined> = process.env): WalletConfig {
  const cert = pem(env.APPLE_PASS_CERT), key = pem(env.APPLE_PASS_KEY), wwdr = pem(env.APPLE_WWDR_CERT);
  const apple = env.APPLE_PASS_TYPE_ID && env.APPLE_TEAM_ID && cert && key && wwdr
    ? { passTypeId: env.APPLE_PASS_TYPE_ID, teamId: env.APPLE_TEAM_ID, certPem: cert, keyPem: key, keyPassphrase: env.APPLE_PASS_KEY_PASSPHRASE || null, wwdrPem: wwdr }
    : null;
  const gkey = pem(env.GOOGLE_WALLET_PRIVATE_KEY);
  const google = env.GOOGLE_WALLET_ISSUER_ID && env.GOOGLE_WALLET_SERVICE_ACCOUNT && gkey
    ? { issuerId: env.GOOGLE_WALLET_ISSUER_ID, serviceAccountEmail: env.GOOGLE_WALLET_SERVICE_ACCOUNT, privateKeyPem: gkey }
    : null;
  return { apple, google, orgName: env.WALLET_ORG_NAME || 'Kynren – The Storied Lands' };
}

// ---------------------------------------------------------------- finding the guest's ticket

export interface WalletTicket {
  reference: string;
  barcode: string; // the ticket's id in the app
  code: string; // what the QR holds
  title: string;
  priceName: string | null;
  night: string | null; // YYYY-MM-DD
  holder: string | null;
}

const DEAD = /CANCEL|REFUND|VOID|EXPIRE/i;

/** The ticket with this barcode in this booking, if the guest's linked orders have it and it is still valid. */
export function findTicket(orders: { reference: string; order: any }[], reference: string, barcode: string): WalletTicket | null {
  for (const o of orders) {
    if (o.reference !== reference || !o.order) continue;
    const nights = (Array.isArray(o.order.nights) ? o.order.nights.map(String) : []).sort();
    const bookingNight = nights.length ? nights[nights.length - 1] : null;
    for (const line of Array.isArray(o.order.lines) ? o.order.lines : []) {
      if (line?.kind !== 'TICKET') continue;
      for (const t of Array.isArray(line.tickets) ? line.tickets : []) {
        if (t?.barcode !== barcode || DEAD.test(String(t.status ?? ''))) continue;
        const night = typeof t.night === 'string' ? t.night : bookingNight;
        return {
          reference,
          barcode,
          code: typeof t.qr === 'string' && t.qr ? t.qr : barcode,
          title: String(line.name ?? 'Ticket'),
          priceName: typeof line.priceName === 'string' ? line.priceName : null,
          night: night && /^\d{4}-\d{2}-\d{2}/.test(night) ? night.slice(0, 10) : null,
          holder: typeof t.holder === 'string' && t.holder ? t.holder : null,
        };
      }
    }
  }
  return null;
}

/** A stable id for a ticket in a wallet (Google object ids allow letters, digits, . _ -). */
export function walletId(t: WalletTicket): string {
  return createHash('sha256').update(`${t.reference}:${t.barcode}`).digest('hex').slice(0, 32);
}

const prettyDay = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });

// ---------------------------------------------------------------- Google Wallet: a signed "save" link

const b64url = (b: Buffer | string) => Buffer.from(b).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');

export function signJwtRs256(payload: object, privateKeyPem: string): string {
  const head = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const body = b64url(JSON.stringify(payload));
  const sig = createSign('RSA-SHA256').update(`${head}.${body}`).sign(privateKeyPem);
  return `${head}.${body}.${b64url(sig)}`;
}

/** The "Save to Google Wallet" link for one ticket. The event class travels in the same signed link. */
export function googleSaveUrl(cfg: GoogleWalletConfig, t: WalletTicket, orgName: string, now = new Date()): string {
  const classId = `${cfg.issuerId}.kynren_event`;
  const objectId = `${cfg.issuerId}.${walletId(t)}`;
  const payload = {
    iss: cfg.serviceAccountEmail,
    aud: 'google',
    typ: 'savetowallet',
    iat: Math.floor(now.getTime() / 1000),
    origins: [],
    payload: {
      eventTicketClasses: [{
        id: classId,
        issuerName: orgName,
        eventName: { defaultValue: { language: 'en-GB', value: orgName } },
        reviewStatus: 'UNDER_REVIEW',
        hexBackgroundColor: '#1b2b4b',
      }],
      eventTicketObjects: [{
        id: objectId,
        classId,
        state: 'ACTIVE',
        ticketHolderName: t.holder ?? undefined,
        ticketType: { defaultValue: { language: 'en-GB', value: t.priceName ? `${t.title} (${t.priceName})` : t.title } },
        reservationInfo: { confirmationCode: t.reference },
        barcode: { type: 'QR_CODE', value: t.code, alternateText: t.barcode },
        ...(t.night ? { validTimeInterval: { start: { date: `${t.night}T00:00:00Z` }, end: { date: `${t.night}T23:59:59Z` } } } : {}),
        textModulesData: t.night ? [{ id: 'night', header: 'Night', body: prettyDay(t.night) }] : [],
      }],
    },
  };
  return `https://pay.google.com/gp/v/save/${signJwtRs256(payload, cfg.privateKeyPem)}`;
}

// ---------------------------------------------------------------- Apple Wallet: a signed .pkpass

export function passJson(cfg: AppleWalletConfig, t: WalletTicket, orgName: string, park: { lat: number; lng: number }) {
  return {
    formatVersion: 1,
    passTypeIdentifier: cfg.passTypeId,
    teamIdentifier: cfg.teamId,
    serialNumber: walletId(t),
    organizationName: orgName,
    description: `${orgName} ticket`,
    logoText: orgName,
    foregroundColor: 'rgb(255, 255, 255)',
    labelColor: 'rgb(255, 205, 214)',
    backgroundColor: 'rgb(27, 43, 75)',
    ...(t.night ? { relevantDate: `${t.night}T18:00:00+00:00` } : {}),
    locations: [{ latitude: park.lat, longitude: park.lng, relevantText: 'Show your ticket at the gate' }],
    barcodes: [{ format: 'PKBarcodeFormatQR', message: t.code, messageEncoding: 'iso-8859-1', altText: t.barcode }],
    eventTicket: {
      primaryFields: [{ key: 'event', label: t.priceName ?? 'Ticket', value: t.title }],
      secondaryFields: t.night ? [{ key: 'night', label: 'Night', value: prettyDay(t.night) }] : [],
      auxiliaryFields: [
        ...(t.holder ? [{ key: 'holder', label: 'Guest', value: t.holder }] : []),
        { key: 'ref', label: 'Booking', value: t.reference },
      ],
      backFields: [{ key: 'code', label: 'Ticket number', value: t.barcode }],
    },
  };
}

/** SHA-1 of every file, as Apple's manifest.json wants. */
export function manifestOf(files: Record<string, Buffer>): Buffer {
  const m: Record<string, string> = {};
  for (const [name, data] of Object.entries(files)) m[name] = createHash('sha1').update(data).digest('hex');
  return Buffer.from(JSON.stringify(m));
}

// CRC-32 for the zip (Node 20 has no zlib.crc32).
const CRC_TABLE = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c >>> 0;
  }
  return t;
})();
export function crc32(buf: Buffer): number {
  let c = 0xffffffff;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

/** A plain zip (files stored, not compressed): all a .pkpass needs. */
export function zipStore(files: Record<string, Buffer>): Buffer {
  const parts: Buffer[] = [];
  const central: Buffer[] = [];
  let offset = 0;
  for (const [name, data] of Object.entries(files)) {
    const nameBuf = Buffer.from(name, 'utf8');
    const crc = crc32(data);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4); // version needed
    local.writeUInt16LE(0x0800, 6); // utf-8 names
    local.writeUInt16LE(0, 8); // stored
    local.writeUInt32LE(0, 10); // time + date
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(data.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBuf.length, 26);
    local.writeUInt16LE(0, 28);
    parts.push(local, nameBuf, data);
    const dir = Buffer.alloc(46);
    dir.writeUInt32LE(0x02014b50, 0);
    dir.writeUInt16LE(20, 4);
    dir.writeUInt16LE(20, 6);
    dir.writeUInt16LE(0x0800, 8);
    dir.writeUInt16LE(0, 10);
    dir.writeUInt32LE(0, 12);
    dir.writeUInt32LE(crc, 16);
    dir.writeUInt32LE(data.length, 20);
    dir.writeUInt32LE(data.length, 24);
    dir.writeUInt16LE(nameBuf.length, 28);
    dir.writeUInt32LE(offset, 42);
    central.push(dir, nameBuf);
    offset += local.length + nameBuf.length + data.length;
  }
  const centralBuf = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(Object.keys(files).length, 8);
  end.writeUInt16LE(Object.keys(files).length, 10);
  end.writeUInt32LE(centralBuf.length, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...parts, centralBuf, end]);
}

/** A plain square PNG in one colour: the pass's required icon and logo, with no picture files to ship. */
export function solidPng(size: number, rgb: [number, number, number]): Buffer {
  const row = Buffer.alloc(1 + size * 3);
  for (let x = 0; x < size; x++) row.set(rgb, 1 + x * 3);
  const raw = Buffer.concat(Array.from({ length: size }, () => row));
  const chunk = (type: string, data: Buffer) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    const td = Buffer.concat([Buffer.from(type, 'ascii'), data]);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(crc32(td));
    return Buffer.concat([len, td, crc]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 2; // truecolour
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(raw)),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}
