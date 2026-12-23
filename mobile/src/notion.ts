import * as SecureStore from 'expo-secure-store';

import * as cache from './cache';
import { unpack } from './deviceDay';

type Json = Record<string, any>;
type Connection = { token: string; daysTable: string };

const storageKey = 'notion';

/** Tests don't wait. */
export const pace = { sleep: (seconds: number) => new Promise<void>((done) => setTimeout(done, seconds * 1000)) };

/** The same messages as on the Mac. */
function message(status: number, answer?: string): string {
  switch (status) {
    case 401: return "Notion doesn't accept this token.";
    case 403: return 'The Notion connection may not read this page. Allow it under its capabilities in Notion.';
    case 404: return "The token can't open that page. In Notion, give the connection access to it.";
    case 429: case 529: return 'Notion is busy. TrackApp tries again soon.';
    default: return `Notion answered: ${answer ?? `error ${status}`}`;
  }
}

async function call(token: string, method: string, path: string, body?: Json): Promise<Json> {
  for (let attempt = 1; ; attempt++) {
    // Notion allows 3 requests a second.
    await pace.sleep(0.35);
    const abort = new AbortController(), timeout = setTimeout(() => abort.abort(), 30_000);
    let response: Response, json: Json;
    try {
      response = await fetch(`https://api.notion.com/v1/${path}`, {
        method, signal: abort.signal, body: body && JSON.stringify(body),
        headers: { Authorization: `Bearer ${token}`, 'Notion-Version': '2026-03-11', 'Content-Type': 'application/json' },
      });
      json = await response.json().catch(() => ({}));
    } catch {
      throw new Error('No connection to Notion.');
    } finally {
      clearTimeout(timeout);
    }
    if (response.status === 200) return json;
    // Notion says how long to wait. Without that, it doesn't want another try.
    const wait = Number(response.headers.get('Retry-After') ?? NaN);
    if (![429, 529].includes(response.status) || attempt >= 4 || !Number.isFinite(wait)) {
      throw new Error(message(response.status, json.message));
    }
    await pace.sleep(Math.min(wait, 120));
  }
}

export function pageID(link: string): string | null {
  const last = link.trim().split(/[?#]/)[0].split('/').filter(Boolean).at(-1) ?? '';
  const id = last.replaceAll('-', '').slice(-32).toLowerCase();
  return /^[0-9a-f]{32}$/.test(id) ? id : null;
}

async function connection(): Promise<Connection | null> {
  const saved = await SecureStore.getItemAsync(storageKey);
  return saved ? JSON.parse(saved) : null;
}

export const isConnected = async () => (await connection()) !== null;

/** Finds the two tables. Only a Mac creates them. */
export async function connect(token: string, pageLink: string): Promise<{ daysTable: string; usageTable: string }> {
  const page = pageID(pageLink);
  if (!page) throw new Error('This is not a link to a Notion page.');
  const tables: Record<string, string> = {};
  let cursor = '';
  do {
    const children = await call(token, 'GET', `blocks/${page}/children?page_size=100${cursor}`);
    for (const block of children.results ?? []) {
      const title = block.child_database?.title;
      if (title !== 'TrackApp Days' && title !== 'TrackApp Usage') continue;
      tables[title] = (await call(token, 'GET', `databases/${block.id}`)).data_sources?.[0]?.id;
    }
    cursor = children.next_cursor ? `&start_cursor=${children.next_cursor}` : '';
  } while (cursor);
  const daysTable = tables['TrackApp Days'], usageTable = tables['TrackApp Usage'];
  if (!daysTable || !usageTable) throw new Error('Connect a Mac first. It creates the tables in this page.');
  if ((await connection())?.daysTable !== daysTable) cache.clear();
  await SecureStore.setItemAsync(storageKey, JSON.stringify({ token, daysTable } satisfies Connection));
  return { daysTable, usageTable };
}

/** Forgets the token and the saved days. Notion keeps its rows. */
export async function disconnect() {
  await SecureStore.deleteItemAsync(storageKey);
  cache.clear();
}

const plainText = (row: Json, column: string): string => {
  const value = row.properties?.[column];
  return (value?.title ?? value?.rich_text ?? []).map((part: Json) => part.plain_text ?? '').join('');
};

/** Saves the rows edited since then into the cache. Returns the newest edit seen. */
export async function fetchDays(since?: Date): Promise<Date> {
  const connected = await connection();
  if (!connected) throw new Error('Connect to Notion first.');
  const body: Json = { page_size: 100, sorts: [{ timestamp: 'last_edited_time', direction: 'ascending' }] };
  if (since) {
    // Notion rounds edit times to the minute.
    body.filter = { timestamp: 'last_edited_time', last_edited_time: { on_or_after: new Date(since.getTime() - 120_000).toISOString() } };
  }
  let newest = since?.getTime() ?? 0;
  for (;;) {
    const page = await call(connected.token, 'POST', `data_sources/${connected.daysTable}/query`, body);
    for (const row of page.results ?? []) {
      newest = Math.max(newest, Date.parse(row.last_edited_time) || 0);
      // Both parts become a file path, so accept only what TrackApp writes.
      const key = /^(\d{4}-\d{2}-\d{2})\|([0-9a-f]{12})$/.exec(plainText(row, 'Key')), day = key && unpack(plainText(row, 'Data'));
      if (day) cache.save(key[1], key[2], day);
    }
    if (!page.has_more || !page.next_cursor) return new Date(newest);
    body.start_cursor = page.next_cursor;
  }
}
