/**
 * The guest app's links: https://<this site>/l/<page of the app>. A phone with the app opens it straight there (see the two
 * files under /.well-known, which Apple and Google read); anybody else gets the page at /l, which says where to get it.
 * Everything here is public information; the store addresses are set once the app is published.
 */
export const APPLE_APP_ID = '48QK43GBAY.com.kynren.storiedlands';
export const ANDROID_PACKAGE = 'com.kynren.storiedlands';

export const appleAssociation = () => ({ applinks: { details: [{ appIDs: [APPLE_APP_ID], components: [{ '/': '/l/*' }] }] } });

/** [fingerprints] is Play's app signing certificate (SHA-256), comma separated; with none yet, nothing is claimed. */
export function assetLinks(fingerprints: string | undefined) {
  const prints = (fingerprints ?? '').split(',').map((f) => f.trim().toUpperCase()).filter((f) => /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/.test(f));
  if (prints.length === 0) return [];
  return [{ relation: ['delegate_permission/common.handle_all_urls'], target: { namespace: 'android_app', package_name: ANDROID_PACKAGE, sha256_cert_fingerprints: prints } }];
}

/** The button that opens the app for somebody who has it. Only plain page names and values go into it. */
export function openInApp(path: string[], query: Record<string, string | string[] | undefined>): string {
  const clean = path.filter((p) => /^[A-Za-z0-9_-]+$/.test(p));
  const params = new URLSearchParams();
  for (const [key, value] of Object.entries(query)) if (typeof value === 'string') params.set(key, value);
  const tail = params.toString();
  return `kynren:///l/${clean.join('/')}${tail ? `?${tail}` : ''}`;
}

/** A store address is used only if it is one. */
export const storeUrl = (value: string | undefined, host: string): string | null => (value?.startsWith(`https://${host}/`) ? value : null);

/** What a link is about, for the preview a messaging app shows and for the page itself. */
export type SharedThing = { name: string; line: string; image: string | null; items: { name: string; price: string | null }[] };

type Listed = { slug: string; name: string; tagline?: string | null; synopsis?: string | null; description?: string | null; cuisine?: string | null; category?: string | null; heroImage?: string | null; images?: string[]; menuItems?: Priced[]; items?: Priced[] };
type Priced = { name: string; priceCents?: number | null; available?: boolean };
export type Bundle = { attractions?: Listed[]; restaurants?: Listed[]; shops?: Listed[] };

const LISTS = { attraction: 'attractions', restaurant: 'restaurants', shop: 'shops' } as const;

/** The show, restaurant or shop a path such as ["restaurant", "waffles"] leads to, or null for any other link. */
export function sharedThing(bundle: Bundle, path: string[]): SharedThing | null {
  const [kind, slug] = path;
  if (!kind || !slug || !Object.hasOwn(LISTS, kind)) return null;
  const found = bundle[LISTS[kind as keyof typeof LISTS]]?.find((x) => x.slug === slug);
  if (!found) return null;
  const items = (found.menuItems ?? found.items ?? []).filter((i) => i.available !== false).map((i) => ({ name: i.name, price: i.priceCents ? `£${(i.priceCents / 100).toFixed(2)}` : null }));
  const line = found.tagline || found.description || found.synopsis || found.cuisine || found.category || 'Kynren – The Storied Lands';
  return { name: found.name, line, image: found.heroImage || found.images?.[0] || null, items };
}
