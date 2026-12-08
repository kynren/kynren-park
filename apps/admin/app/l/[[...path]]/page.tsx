import { cache } from 'react';
import { openInApp, sharedThing, storeUrl, type SharedThing } from '../../../lib/app-links';

// Where a shared link lands on a phone without the app, and what a messaging app reads for its preview. Public: no sign-in.
export const dynamic = 'force-dynamic'; // the store addresses are read when asked for, not when the site is built

type Props = { params: Promise<{ path?: string[] }>; searchParams: Promise<Record<string, string | string[] | undefined>> };

/** The park's published content. Without it the page still says where to get the app. */
const lookUp = cache(async (path: string): Promise<SharedThing | null> => {
  const api = process.env.API_INTERNAL_URL || process.env.NEXT_PUBLIC_API_URL || 'http://localhost:4000';
  try {
    const res = await fetch(`${api.replace(/\/api\/?$/, '')}/api/sync/bundle`, { cache: 'no-store', signal: AbortSignal.timeout(4000) });
    return res.ok ? sharedThing(await res.json(), path.split('/')) : null;
  } catch {
    return null;
  }
});

export async function generateMetadata({ params }: Props) {
  const thing = await lookUp(((await params).path ?? []).join('/'));
  const title = thing ? `${thing.name} · Kynren` : 'Kynren – The Storied Lands';
  const description = thing ? thing.line.slice(0, 160) : 'Open this in the Kynren app.';
  return {
    title,
    description,
    robots: { index: false, follow: false },
    openGraph: { title, description, type: 'website', siteName: 'Kynren – The Storied Lands', ...(thing?.image ? { images: [thing.image] } : {}) },
    twitter: { card: thing?.image ? 'summary_large_image' : 'summary', title, description },
  };
}

const button = { display: 'block', padding: '16px 20px', borderRadius: 999, fontWeight: 800, fontSize: 16, textDecoration: 'none' } as const;

export default async function GetTheApp({ params, searchParams }: Props) {
  const [{ path = [] }, query] = [await params, await searchParams];
  const thing = await lookUp(path.join('/'));
  const play = storeUrl(process.env.PLAY_STORE_URL, 'play.google.com');
  const apple = storeUrl(process.env.APP_STORE_URL, 'apps.apple.com');
  return (
    <main style={{ minHeight: '100vh', display: 'grid', placeItems: 'center', padding: 24, background: '#1B2B4B', color: '#fff', textAlign: 'center' }}>
      <div style={{ maxWidth: 380, width: '100%', display: 'grid', gap: 14 }}>
        <div style={{ letterSpacing: 4, fontWeight: 800, color: '#D6B86A' }}>KYNREN</div>
        {thing?.image && <img src={thing.image} alt="" style={{ width: '100%', aspectRatio: '4 / 3', objectFit: 'cover', borderRadius: 20 }} />}
        <h1 style={{ margin: 0, fontSize: 28, lineHeight: 1.2 }}>{thing ? thing.name : 'Open this in the Kynren app'}</h1>
        {thing && <p style={{ margin: 0, opacity: 0.85, lineHeight: 1.5, whiteSpace: 'pre-line' }}>{thing.line}</p>}
        {thing && thing.items.length > 0 && (
          <ul style={{ listStyle: 'none', margin: 0, padding: '6px 16px', borderRadius: 16, background: 'rgba(255,255,255,0.08)', textAlign: 'left' }}>
            {thing.items.slice(0, 12).map((item, i) => (
              <li key={i} style={{ display: 'flex', justifyContent: 'space-between', gap: 12, padding: '8px 0' }}>
                <span>{item.name}</span>
                {item.price && <strong>{item.price}</strong>}
              </li>
            ))}
          </ul>
        )}
        <p style={{ margin: '4px 0 8px', opacity: 0.85, lineHeight: 1.5 }}>
          {play || apple ? 'Download the free app, then tap the link again to open it there.' : 'The Kynren app is coming soon to the App Store and Google Play. Keep this link and tap it again once you have it.'}
        </p>
        {apple && <a href={apple} style={{ ...button, background: '#fff', color: '#1B2B4B' }}>Download on the App Store</a>}
        {play && <a href={play} style={{ ...button, background: '#fff', color: '#1B2B4B' }}>Get it on Google Play</a>}
        {process.env.APP_LINKS_LIVE === 'true' && <a href={openInApp(path, query)} style={{ ...button, background: '#DB0833', color: '#fff' }}>I have the app: open it</a>}
      </div>
    </main>
  );
}
