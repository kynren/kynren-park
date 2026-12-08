import { BadRequestException } from '@nestjs/common';

/** One clip on a show's page: where it is, a still from it, and what to call it. */
export interface ShowVideo {
  url: string;
  poster?: string;
  title?: string;
}

const MAX_VIDEOS = 10;
const link = (v: unknown): string | undefined => (typeof v === 'string' && /^https?:\/\//.test(v) ? v : undefined);

/**
 * A show's videos as the admin sends them, tidied. Uploaded files arrive here already hosted and swapped for their
 * address; one still embedded was refused by the file store, and is reported rather than quietly dropped.
 */
export function showVideos(value: unknown): ShowVideo[] {
  if (!Array.isArray(value)) return [];
  const out: ShowVideo[] = [];
  for (const item of value as Array<Record<string, unknown> | null>) {
    if (typeof item?.url === 'string' && item.url.startsWith('data:')) {
      throw new BadRequestException('That video could not be stored. Use an MP4 under 15 MB.');
    }
    const url = link(item?.url);
    if (!url) continue;
    const poster = link(item?.poster);
    const title = typeof item?.title === 'string' ? item.title.trim().slice(0, 80) : '';
    out.push({ url, ...(poster ? { poster } : {}), ...(title ? { title } : {}) });
  }
  return out.slice(0, MAX_VIDEOS);
}
