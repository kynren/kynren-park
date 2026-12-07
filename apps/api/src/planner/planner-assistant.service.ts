import { BadRequestException, HttpException, HttpStatus, Injectable, Logger, ServiceUnavailableException } from '@nestjs/common';
import Anthropic from '@anthropic-ai/sdk';
import { z } from 'zod';
import { PrismaService } from '../prisma/prisma.service.js';
import { ScheduleService } from '../schedule/schedule.service.js';

/**
 * The planning assistant: turns what a guest types ("two kids, arriving 11, gran can't walk far") into the settings of the
 * app's day planner, with a short reply in their language.
 *
 * It only chooses settings. The times in a plan are worked out by the app from the programme, so nothing here can make up
 * a show. It is off until ANTHROPIC_API_KEY is set on the server, and nothing a guest types is stored or logged.
 */

export const LANGUAGES = { en: 'English', fr: 'French', es: 'Spanish', de: 'German', nl: 'Dutch' } as const;
const DIETS = ['Vegetarian', 'Vegan', 'Gluten free', 'Dairy free', 'Nut free'] as const;
const MAX_MESSAGE = 500;
const MAX_HISTORY = 8;
const DEFAULT_DAILY_LIMIT = 500;

const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);

export const plannerSettings = z.object({
  mode: z.enum(['day', 'evening']),
  arrive: time.nullable(),
  leave: time.nullable(),
  mustSee: z.array(z.string()),
  niceToSee: z.array(z.string()),
  skip: z.array(z.string()),
  lunch: z.boolean(),
  dinner: z.boolean(),
  diets: z.array(z.enum(DIETS)),
  stepFree: z.boolean(),
  slowPace: z.boolean(),
  avoidLoud: z.boolean(),
  withChildren: z.boolean(),
});
export type PlannerSettings = z.infer<typeof plannerSettings>;

const answer = z.object({ reply: z.string(), settings: plannerSettings });

const list = { type: 'array', items: { type: 'string' } } as const;
const maybeTime = { anyOf: [{ type: 'string' }, { type: 'null' }] } as const;
const flag = { type: 'boolean' } as const;

/** The same shape as [answer], as the API's structured output takes it. */
export const ANSWER_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['reply', 'settings'],
  properties: {
    reply: { type: 'string' },
    settings: {
      type: 'object',
      additionalProperties: false,
      required: ['mode', 'arrive', 'leave', 'mustSee', 'niceToSee', 'skip', 'lunch', 'dinner', 'diets', 'stepFree', 'slowPace', 'avoidLoud', 'withChildren'],
      properties: {
        mode: { type: 'string', enum: ['day', 'evening'] },
        arrive: maybeTime,
        leave: maybeTime,
        mustSee: list,
        niceToSee: list,
        skip: list,
        lunch: flag,
        dinner: flag,
        diets: { type: 'array', items: { type: 'string', enum: [...DIETS] } },
        stepFree: flag,
        slowPace: flag,
        avoidLoud: flag,
        withChildren: flag,
      },
    },
  },
};

const RULES = `You help a guest of Kynren – The Storied Lands, a theme park in Bishop Auckland, England, plan their visit.

The app has a planner that works out the actual timetable from the day's programme. Your job is to turn what the guest says
into that planner's settings, and to answer them briefly.

- Return the complete settings every time: keep what was already set unless the guest changes it.
- mustSee, niceToSee and skip hold show ids from the list below. A show the guest does not mention stays where it was.
- arrive and leave are 24-hour HH:MM, or null when the guest has not said.
- mode is "evening" when the guest is planning the evening, otherwise "day".
- stepFree is for wheelchairs and pushchairs; slowPace for anyone who cannot walk far or fast; avoidLoud for noise,
  fire or crowds being a problem; withChildren when children are coming.
- reply: at most two short sentences, in the guest's language, saying what you set or answering their question from the
  facts below. Never state a show time or promise that something fits: the planner shows the times. If the facts do not
  answer a question, say you don't know and suggest asking park staff.
- Only help with visiting the park. Do not ask for names, medical conditions or other personal details.`;

export interface AssistantRequest {
  message?: unknown;
  history?: unknown;
  settings?: unknown;
  language?: unknown;
  date?: unknown;
}

type Reply = Pick<Anthropic.Beta.BetaMessage, 'content' | 'stop_reason' | 'usage'>;

@Injectable()
export class PlannerAssistantService {
  private readonly logger = new Logger(PlannerAssistantService.name);
  private client?: Anthropic;
  private day = '';
  private asked = 0;

  constructor(
    private readonly prisma: PrismaService,
    private readonly schedule: ScheduleService,
  ) {}

  available(): boolean {
    return Boolean(process.env.ANTHROPIC_API_KEY);
  }

  /** The call to the model, apart so that a test can stand in for it. */
  protected send(params: Anthropic.Beta.MessageCreateParamsNonStreaming): Promise<Reply> {
    this.client ??= new Anthropic({ maxRetries: 1, timeout: 40_000 });
    return this.client.beta.messages.create(params);
  }

  /** What the assistant knows of the park. The same words every time for the same content, so the API can reuse it. */
  async facts(): Promise<{ text: string; showIds: Set<string> }> {
    const [attractions, restaurants] = await Promise.all([
      this.prisma.attraction.findMany({ where: { active: true }, orderBy: [{ sortOrder: 'asc' }, { name: 'asc' }] }),
      this.prisma.restaurant.findMany({ where: { active: true }, orderBy: { name: 'asc' }, include: { menuItems: { where: { available: true } } } }),
    ]);
    const shows = attractions.map((a) =>
      [
        `- id ${a.id}: ${a.name}${a.category === 'EVENING_SHOW' ? ' (the evening show)' : ''}, ${a.durationMins} minutes.`,
        a.tagline ?? '',
        a.sensoryLevel ? `Intensity: ${a.sensoryLevel}.` : '',
        a.sensoryNotes ?? '',
        a.covered ? 'Under cover.' : '',
        a.wheelchairAccessible ? 'Wheelchair accessible.' : '',
      ]
        .filter(Boolean)
        .join(' '),
    );
    const eat = restaurants.map((r) => {
      const diets = [...new Set(r.menuItems.flatMap((m) => m.dietaryTags))].sort();
      return `- ${r.name}${r.cuisine ? ` (${r.cuisine})` : ''}${r.openingHours ? `, open ${r.openingHours}` : ''}${diets.length ? `, menu marks: ${diets.join(', ')}` : ''}`;
    });
    return {
      text: `${RULES}\n\nShows and attractions:\n${shows.join('\n')}\n\nPlaces to eat:\n${eat.join('\n')}`,
      showIds: new Set(attractions.map((a) => a.id)),
    };
  }

  async ask(body: AssistantRequest): Promise<{ reply: string; settings: PlannerSettings }> {
    if (!this.available()) throw new ServiceUnavailableException('The planning assistant is not switched on.');
    const message = typeof body?.message === 'string' ? body.message.trim() : '';
    if (!message || message.length > MAX_MESSAGE) throw new BadRequestException('Tell me about your visit in a sentence or two.');
    const language = typeof body.language === 'string' && body.language in LANGUAGES ? (body.language as keyof typeof LANGUAGES) : 'en';
    const date = typeof body.date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(body.date) ? body.date : new Date().toISOString().slice(0, 10);
    const current = plannerSettings.safeParse(body.settings);
    const history = (Array.isArray(body.history) ? body.history : [])
      .filter((h): h is { role: string; text: string } => !!h && typeof h.role === 'string' && typeof h.text === 'string')
      .slice(-MAX_HISTORY)
      .map((h) => `${h.role === 'guest' ? 'Guest' : 'You'}: ${h.text.slice(0, MAX_MESSAGE)}`);
    this.count();

    const { text: system, showIds } = await this.facts();
    const programme = (await this.schedule.byDate(date))
      .filter((s) => s.status !== 'CANCELLED')
      .map((s) => `${(s.revisedStart ?? s.startTime).toISOString().slice(11, 16)} ${s.attraction.name}`)
      .sort();
    const content = [
      `Reply in ${LANGUAGES[language]}.`,
      `The visit is on ${date}. That day's programme: ${programme.length ? programme.join('; ') : 'no shows are listed'}.`,
      `Planner settings now: ${current.success ? JSON.stringify(current.data) : 'none yet'}`,
      history.length ? `Conversation so far:\n${history.join('\n')}` : '',
      `The guest says: ${message}`,
    ]
      .filter(Boolean)
      .join('\n\n');

    const model = process.env.PLANNER_AI_MODEL || 'claude-opus-5-5';
    // a declined request is re-run on another model by the API itself, where the model offers that
    const fallback = /^claude-(opus|sonnet)-5-5$/.test(model);
    let response: Reply;
    try {
      response = await this.send({
        model,
        max_tokens: 4000,
        ...(fallback ? { betas: ['server-side-fallback-2026-07-01'], fallbacks: 'default' as const } : {}),
        system: [{ type: 'text', text: system, cache_control: { type: 'ephemeral' } }],
        output_config: { effort: 'low', format: { type: 'json_schema', schema: ANSWER_SCHEMA } },
        messages: [{ role: 'user', content }],
      });
    } catch (e) {
      if (e instanceof Anthropic.RateLimitError) throw new HttpException('The planning assistant is busy. Try again in a minute.', HttpStatus.TOO_MANY_REQUESTS);
      this.logger.error(`Planning assistant call failed: ${e instanceof Anthropic.APIError ? `${e.status} ${e.name}` : (e as Error).name}`);
      throw new ServiceUnavailableException('The planning assistant is not available just now.');
    }
    // how much was used, and nothing of what was said
    this.logger.log(`assistant tokens in=${response.usage.input_tokens} cached=${response.usage.cache_read_input_tokens ?? 0} out=${response.usage.output_tokens}`);

    if (response.stop_reason === 'refusal') throw new BadRequestException('I can only help with planning your visit.');
    const raw = response.content.flatMap((b) => (b.type === 'text' ? [b.text] : [])).join('');
    let parsed: ReturnType<typeof answer.safeParse>;
    try {
      parsed = answer.safeParse(JSON.parse(raw));
    } catch {
      parsed = answer.safeParse(null);
    }
    if (response.stop_reason === 'max_tokens' || !parsed.success) throw new ServiceUnavailableException('The planning assistant is not available just now.');

    const known = (ids: string[]) => [...new Set(ids.filter((id) => showIds.has(id)))];
    const s = parsed.data.settings;
    return { reply: parsed.data.reply.slice(0, 600), settings: { ...s, mustSee: known(s.mustSee), niceToSee: known(s.niceToSee), skip: known(s.skip) } };
  }

  /** A ceiling on what the assistant can cost in a day, kept in memory: there is one API instance. */
  private count(): void {
    const today = new Date().toISOString().slice(0, 10);
    if (today !== this.day) {
      this.day = today;
      this.asked = 0;
    }
    const limit = Number(process.env.PLANNER_AI_DAILY_LIMIT) || DEFAULT_DAILY_LIMIT;
    if (++this.asked > limit) throw new HttpException('The planning assistant has had a busy day. Please use the planner below.', HttpStatus.TOO_MANY_REQUESTS);
  }
}
