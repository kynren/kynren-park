import { describe, expect, it } from 'vitest';
import { appleAssociation, assetLinks, openInApp, storeUrl } from '../lib/app-links';

describe('the guest app links', () => {
  it('claims only the /l pages for the app', () => {
    expect(appleAssociation().applinks.details[0]).toEqual({ appIDs: ['48QK43GBAY.com.kynren.storiedlands'], components: [{ '/': '/l/*' }] });
  });

  it('claims nothing for Android until a real signing fingerprint is set', () => {
    expect(assetLinks(undefined)).toEqual([]);
    expect(assetLinks('not-a-fingerprint')).toEqual([]);
    const print = Array.from({ length: 32 }, () => 'ab').join(':');
    expect(assetLinks(` ${print} `)[0].target.sha256_cert_fingerprints).toEqual([print.toUpperCase()]);
  });

  it('builds the open button from plain page names only', () => {
    expect(openInApp(['attraction', 'land-of-the-vikings'], {})).toBe('kynren:///l/attraction/land-of-the-vikings');
    expect(openInApp(['group'], { join: 'AB3K7M' })).toBe('kynren:///l/group?join=AB3K7M');
    expect(openInApp(['..', 'a"><b', 'shows'], {})).toBe('kynren:///l/shows');
  });

  it('takes a store address only from that store', () => {
    expect(storeUrl('https://play.google.com/store/apps/details?id=x', 'play.google.com')).toContain('play.google.com');
    expect(storeUrl('https://example.com/app', 'play.google.com')).toBeNull();
    expect(storeUrl(undefined, 'apps.apple.com')).toBeNull();
  });
});
