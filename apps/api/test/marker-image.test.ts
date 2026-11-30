import { test, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
// The compiled controller: run `nest build` first (the npm script does).
import { ManageController } from '../dist/admin/manage.controller.js';

// A map pin shows its attraction's (restaurant's, shop's) featured picture unless an admin gave the pin its own.
// Pins placed earlier carry a copy of the featured picture; when that picture changes, the copy must go.

type Place = { id: string; heroImage: string | null; poiId: string | null };
type Pin = { id: string; image: string | null };

let places: Place[];
let pins: Pin[];

const table = {
  findUnique: async ({ where }: any) => {
    const p = places.find((x) => x.id === where.id);
    return p ? { heroImage: p.heroImage, poiId: p.poiId } : null;
  },
  update: async ({ where, data }: any) => Object.assign(places.find((x) => x.id === where.id)!, data),
};
const prisma = {
  attraction: table,
  restaurant: table,
  shop: table,
  pointOfInterest: {
    updateMany: async ({ where, data }: any) => {
      const hit = pins.filter((p) => p.id === where.id && p.image === where.image);
      hit.forEach((p) => Object.assign(p, data));
      return { count: hit.length };
    },
  },
};
const ctl = new ManageController(prisma as any, {} as any);

beforeEach(() => {
  places = [{ id: 'a1', heroImage: 'https://h/old.jpg', poiId: 'p1' }];
  pins = [{ id: 'p1', image: null }];
});

test('a pin holding a copy of the old picture lets go of it when the attraction gets a new one', async () => {
  pins[0].image = 'https://h/old.jpg';
  await ctl.updateAttraction('a1', { heroImage: 'https://h/new.jpg' });
  assert.equal(pins[0].image, null);
  assert.equal(places[0].heroImage, 'https://h/new.jpg');
});

test('a pin picture an admin chose on purpose is kept', async () => {
  pins[0].image = 'https://h/own-pin.png';
  await ctl.updateAttraction('a1', { heroImage: 'https://h/new.jpg' });
  assert.equal(pins[0].image, 'https://h/own-pin.png');
});

test('removing the attraction picture also lets go of the copy', async () => {
  pins[0].image = 'https://h/old.jpg';
  await ctl.updateAttraction('a1', { heroImage: null });
  assert.equal(pins[0].image, null);
});

test('saving other fields leaves the pin alone', async () => {
  pins[0].image = 'https://h/old.jpg';
  await ctl.updateAttraction('a1', { name: 'Birds of Prey' });
  await ctl.updateAttraction('a1', { heroImage: 'https://h/old.jpg' }); // same picture again
  assert.equal(pins[0].image, 'https://h/old.jpg');
});

test('restaurants and shops follow the same rule', async () => {
  pins[0].image = 'https://h/old.jpg';
  await ctl.updateRestaurant('a1', { heroImage: 'https://h/new.jpg' });
  assert.equal(pins[0].image, null);
  places[0].heroImage = 'https://h/old.jpg';
  pins[0].image = 'https://h/old.jpg';
  await ctl.updateShop('a1', { heroImage: 'https://h/new.jpg' });
  assert.equal(pins[0].image, null);
});

test('an attraction with no pin is saved as normal', async () => {
  places[0].poiId = null;
  await ctl.updateAttraction('a1', { heroImage: 'https://h/new.jpg' });
  assert.equal(places[0].heroImage, 'https://h/new.jpg');
});
