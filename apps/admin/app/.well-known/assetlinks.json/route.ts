import { assetLinks } from '../../../lib/app-links';

export const dynamic = 'force-dynamic';
export const GET = () => Response.json(assetLinks(process.env.ANDROID_CERT_SHA256));
