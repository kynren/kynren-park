import { test } from 'node:test';
import assert from 'node:assert/strict';
// The compiled helper: run `nest build` first (the npm script does).
import { showVideos } from '../dist/admin/show-videos.util.js';

test('keeps each video with its still and caption, and nothing else', () => {
  const url = 'https://park.example/api/media/abc';
  assert.deepEqual(showVideos([{ url, poster: `${url}p`, title: '  The finale  ', extra: 1 }]), [{ url, poster: `${url}p`, title: 'The finale' }]);
  assert.deepEqual(showVideos([{ url, poster: '', title: '' }]), [{ url }]);
});

test('drops entries with no address, and holds the list to ten', () => {
  assert.deepEqual(showVideos([null, {}, { url: 'javascript:alert(1)' }, 'x']), []);
  assert.deepEqual(showVideos(undefined), []);
  assert.equal(showVideos(Array.from({ length: 14 }, (_, i) => ({ url: `https://park.example/${i}` }))).length, 10);
});

test('says so when an upload was not stored', () => {
  assert.throws(() => showVideos([{ url: 'data:video/mp4;base64,AAAA' }]), /could not be stored/);
});
