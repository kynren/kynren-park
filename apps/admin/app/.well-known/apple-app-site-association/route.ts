import { appleAssociation } from '../../../lib/app-links';

export const dynamic = 'force-dynamic';
export const GET = () => Response.json(appleAssociation());
