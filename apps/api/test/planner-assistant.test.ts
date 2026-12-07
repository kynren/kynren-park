import { test, before } from 'node:test';
import assert from 'node:assert/strict';

/** The planning assistant with the model stood in for: no key is needed and nothing leaves the machine. */
let Service: any;
before(async () => {
  Service = (await import('../dist/planner/planner-assistant.service.js')).PlannerAssistantService;
});

const settings = { mode: 'day', arrive: '11:00', leave: null, mustSee: ['v', 'made-up'], niceToSee: [], skip: [], lunch: true, dinner: false, diets: ['Vegetarian'], stepFree: false, slowPace: true, avoidLoud: false, withChildren: true };

function make(reply: unknown, stop = 'end_turn') {
  const sent: any[] = [];
  const prisma = {
    attraction: { findMany: async () => [{ id: 'v', name: 'Land of the Vikings', category: 'VIKINGS', durationMins: 25, tagline: 'Warriors clash', sensoryLevel: 'loud', sensoryNotes: null, covered: false, wheelchairAccessible: true }] },
    restaurant: { findMany: async () => [{ name: 'Pizza Shop', cuisine: 'Pizza', openingHours: '10:30–18:00', menuItems: [{ dietaryTags: ['veg', 'gf'] }] }] },
  };
  const schedule = { byDate: async () => [{ status: 'SCHEDULED', revisedStart: null, startTime: new Date('2026-12-08T14:00:00Z'), attraction: { name: 'Land of the Vikings' } }] };
  const service = new Service(prisma, schedule);
  service.send = async (params: any) => {
    sent.push(params);
    return { stop_reason: stop, usage: { input_tokens: 10, output_tokens: 5 }, content: [{ type: 'text', text: typeof reply === 'string' ? reply : JSON.stringify(reply) }] };
  };
  return { service, sent };
}

test('it is switched off, and says so, without a key', async () => {
  delete process.env.ANTHROPIC_API_KEY;
  const { service, sent } = make({});
  assert.equal(service.available(), false);
  await assert.rejects(() => service.ask({ message: 'hello' }), /not switched on/);
  assert.equal(sent.length, 0);
});

test('a guest’s words go out with the park’s facts and come back as settings the app can use', async () => {
  process.env.ANTHROPIC_API_KEY = 'test-key-never-sent';
  const { service, sent } = make({ reply: 'D’accord.', settings });
  const done = await service.ask({ message: 'two kids, arriving 11, gran can’t walk far', language: 'fr', date: '2026-12-08', history: [{ role: 'guest', text: 'bonjour' }] });
  assert.equal(done.reply, 'D’accord.');
  assert.deepEqual(done.settings.mustSee, ['v'], 'a show the park does not have is dropped');
  assert.equal(done.settings.slowPace, true);
  const params = sent[0];
  assert.equal(params.model, 'claude-opus-5-5');
  assert.equal(params.output_config.format.type, 'json_schema');
  assert.deepEqual(params.system[0].cache_control, { type: 'ephemeral' });
  assert.match(params.system[0].text, /id v: Land of the Vikings, 25 minutes/);
  assert.match(params.system[0].text, /Pizza Shop \(Pizza\), open 10:30–18:00, menu marks: gf, veg/);
  assert.match(params.messages[0].content, /Reply in French/);
  assert.match(params.messages[0].content, /14:00 Land of the Vikings/);
  assert.match(params.messages[0].content, /Guest: bonjour/);
});

test('empty or very long messages, refusals and unreadable answers are turned into plain errors', async () => {
  process.env.ANTHROPIC_API_KEY = 'test-key-never-sent';
  await assert.rejects(() => make({}).service.ask({ message: ' ' }), /a sentence or two/);
  await assert.rejects(() => make({}).service.ask({ message: 'x'.repeat(501) }), /a sentence or two/);
  await assert.rejects(() => make('', 'refusal').service.ask({ message: 'hi' }), /only help with planning/);
  await assert.rejects(() => make('not json').service.ask({ message: 'hi' }), /not available/);
  await assert.rejects(() => make({ reply: 'x', settings: { ...settings, arrive: '25:99' } }).service.ask({ message: 'hi' }), /not available/);
});

test('there is a ceiling for the day', async () => {
  process.env.ANTHROPIC_API_KEY = 'test-key-never-sent';
  process.env.PLANNER_AI_DAILY_LIMIT = '2';
  const { service } = make({ reply: 'ok', settings });
  await service.ask({ message: 'one' });
  await service.ask({ message: 'two' });
  await assert.rejects(() => service.ask({ message: 'three' }), /busy day/);
  delete process.env.PLANNER_AI_DAILY_LIMIT;
});
