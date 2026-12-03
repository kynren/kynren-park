import { test } from 'node:test';
import assert from 'node:assert/strict';
import { locationChange } from '../src/admin/inside.util.js';

test('a place is either on its own pin or inside a section, never both', () => {
  assert.deepEqual(locationChange({ insidePoiId: 'fruma' }), { insidePoiId: 'fruma', poiId: null });
  assert.deepEqual(locationChange({ poiId: 'pin' }), { poiId: 'pin', insidePoiId: null });
  assert.deepEqual(locationChange({ poiId: 'pin', insidePoiId: 'fruma' }), { insidePoiId: 'fruma', poiId: null });
  assert.deepEqual(locationChange({ poiId: null, insidePoiId: null }), { poiId: null, insidePoiId: null });
  assert.deepEqual(locationChange({ poiId: '' }), { poiId: null });
});

test('an edit that says nothing about location leaves it alone', () => {
  assert.deepEqual(locationChange({}), {});
});
