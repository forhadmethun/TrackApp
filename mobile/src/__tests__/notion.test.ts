import * as cache from '../cache';
import { pack, type DeviceDay } from '../deviceDay';
import { connect, disconnect, fetchDays, pace, pageID } from '../notion';

const page = 'https://www.notion.so/me/TrackApp-0123456789abcdef0123456789abcdef?pvs=4';
const day: DeviceDay = { device: 'Phone', apps: {}, visits: [] };
let answers: { status?: number; headers?: Record<string, string>; json: unknown }[];
let requests: { method: string; path: string; body: any; headers: Record<string, string> }[];
let waits: number[];

const row = (key: string, data = pack(day), edited = '2026-12-23T10:00:00.000Z') => ({
  last_edited_time: edited,
  properties: {
    Key: { title: [{ plain_text: key }] },
    // Notion splits long text.
    Data: { rich_text: [{ plain_text: data.slice(0, 5) }, { plain_text: data.slice(5) }] },
  },
});
const results = (rows: unknown[], next?: string) => ({ json: { results: rows, has_more: !!next, next_cursor: next ?? null } });

beforeEach(async () => {
  [answers, requests, waits] = [[], [], []];
  await disconnect();
  pace.sleep = async (seconds) => void waits.push(seconds);
  globalThis.fetch = jest.fn(async (url: string, init: any) => {
    requests.push({ method: init.method, path: url.replace('https://api.notion.com/v1/', ''), body: init.body && JSON.parse(init.body), headers: init.headers });
    const answer = answers.shift();
    if (!answer) throw new TypeError('Network request failed');
    return { status: answer.status ?? 200, headers: new Headers(answer.headers), json: async () => answer.json };
  }) as any;
});

const connected = async () => {
  answers.push(
    { json: { results: [{ type: 'paragraph', id: 'x' }, { id: 'u', child_database: { title: 'TrackApp Usage' } }], has_more: true, next_cursor: 'n' } },
    { json: { data_sources: [{ id: 'usage' }] } },
    { json: { results: [{ id: 'd', child_database: { title: 'TrackApp Days' } }], has_more: false, next_cursor: null } },
    { json: { data_sources: [{ id: 'days' }] } },
  );
  const tables = await connect('good', page);
  requests = [];
  return tables;
};

test('page links', () => {
  const id = '0123456789abcdef0123456789abcdef';
  expect(pageID(page)).toBe(id);
  expect(pageID(' https://app.notion.com/p/01234567-89ab-cdef-0123-456789abcdef ')).toBe(id);
  expect(pageID('https://www.notion.so/me')).toBeNull();
  expect(pageID('')).toBeNull();
});

test('finds both tables over several pages', async () => {
  expect(await connected()).toEqual({ daysTable: 'days', usageTable: 'usage' });
});

test('missing tables need a Mac first', async () => {
  answers.push(results([]));
  await expect(connect('good', page)).rejects.toThrow('Connect a Mac first.');
});

test('a wrong token says the same as on the Mac and is not saved', async () => {
  answers.push({ status: 401, json: { message: 'API token is invalid.' } });
  await expect(connect('bad', page)).rejects.toThrow("Notion doesn't accept this token.");
  await expect(fetchDays()).rejects.toThrow('Connect to Notion first.');
});

test('saves every page of rows and returns the newest edit', async () => {
  await connected();
  answers.push(
    results([row('2026-12-22|0123456789ab')], 'next'),
    results([row('2026-12-23|0123456789ab', pack(day), '2026-12-23T11:00:00.000Z')]),
  );
  expect(await fetchDays()).toEqual(new Date('2026-12-23T11:00:00.000Z'));
  expect(cache.daysOn('2026-12-22')).toEqual([{ id: '0123456789ab', day }]);
  expect(cache.daysOn('2026-12-23')).toHaveLength(1);
  expect(requests.map((r) => [r.method, r.path, r.body.start_cursor])).toEqual([
    ['POST', 'data_sources/days/query', undefined],
    ['POST', 'data_sources/days/query', 'next'],
  ]);
  expect(requests[0].headers).toMatchObject({ Authorization: 'Bearer good', 'Notion-Version': '2026-03-11' });
});

test('waits as long as Notion says', async () => {
  await connected();
  answers.push({ status: 429, headers: { 'Retry-After': '7' }, json: {} }, results([]));
  await fetchDays();
  expect(waits).toContain(7);
});

test('skips strange and damaged rows and keeps the rest', async () => {
  await connected();
  answers.push(
    results([
      row('../../evil|0123456789ab'), row('2026-12-23|../evil'), row('2026-12-23|0123456789ab|x'),
      row('2026-12-23|0123456789ab', 'damaged'), { properties: {} }, row('2026-12-23|ba9876543210'),
    ]),
  );
  await fetchDays();
  expect(cache.daysOn('2026-12-23').map((found) => found.id)).toEqual(['ba9876543210']);
});

test('the second fetch asks only for newer rows', async () => {
  await connected();
  answers.push(results([]));
  await fetchDays(new Date('2026-12-23T11:00:00.000Z'));
  expect(requests[0].body.filter).toEqual({
    timestamp: 'last_edited_time',
    last_edited_time: { on_or_after: '2026-12-23T10:58:00.000Z' },
  });
});

test('offline keeps the saved days', async () => {
  await connected();
  answers.push(results([row('2026-12-23|0123456789ab')]));
  await fetchDays();
  await expect(fetchDays()).rejects.toThrow('No connection to Notion.');
  expect(cache.daysOn('2026-12-23')).toHaveLength(1);
});
