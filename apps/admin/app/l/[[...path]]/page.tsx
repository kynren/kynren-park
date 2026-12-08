import { openInApp, storeUrl } from '../../../lib/app-links';

// Where a shared link lands on a phone without the app. Public: no sign-in, no data.
export const dynamic = 'force-dynamic'; // the store addresses are read when asked for, not when the site is built
export const metadata = { title: 'Kynren – The Storied Lands', description: 'Open this in the Kynren app.', robots: { index: false, follow: false } };

type Props = { params: Promise<{ path?: string[] }>; searchParams: Promise<Record<string, string | string[] | undefined>> };

const button = { display: 'block', padding: '16px 20px', borderRadius: 999, fontWeight: 800, fontSize: 16, textDecoration: 'none' } as const;

export default async function GetTheApp({ params, searchParams }: Props) {
  const [{ path = [] }, query] = [await params, await searchParams];
  const play = storeUrl(process.env.PLAY_STORE_URL, 'play.google.com');
  const apple = storeUrl(process.env.APP_STORE_URL, 'apps.apple.com');
  return (
    <main style={{ minHeight: '100vh', display: 'grid', placeItems: 'center', padding: 24, background: '#1B2B4B', color: '#fff', textAlign: 'center' }}>
      <div style={{ maxWidth: 380, width: '100%', display: 'grid', gap: 14 }}>
        <div style={{ letterSpacing: 4, fontWeight: 800, color: '#D6B86A' }}>KYNREN</div>
        <h1 style={{ margin: 0, fontSize: 28, lineHeight: 1.2 }}>Open this in the Kynren app</h1>
        <p style={{ margin: '0 0 8px', opacity: 0.85, lineHeight: 1.5 }}>
          {play || apple ? 'Download the free app, then tap the link again to see what was shared with you.' : 'The Kynren app is coming soon to the App Store and Google Play. Keep this link and tap it again once you have it.'}
        </p>
        {apple && <a href={apple} style={{ ...button, background: '#fff', color: '#1B2B4B' }}>Download on the App Store</a>}
        {play && <a href={play} style={{ ...button, background: '#fff', color: '#1B2B4B' }}>Get it on Google Play</a>}
        {process.env.APP_LINKS_LIVE === 'true' && <a href={openInApp(path, query)} style={{ ...button, background: '#DB0833', color: '#fff' }}>I have the app: open it</a>}
      </div>
    </main>
  );
}
