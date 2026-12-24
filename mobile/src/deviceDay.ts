import { deflateRaw, inflateRaw } from 'pako';

import { isCategory, type Category } from './categories';

/** `link` is always an activity code, `#category#name`. Times are whole seconds since 1970. */
export type Visit = { app: string; start: number; end: number; link?: string };
export type AppUsage = { name: string; seconds: number; hours: Record<string, number>; category: Category };

/** One day of one device, as it travels through Notion. */
export type DeviceDay = { device: string; apps: Record<string, AppUsage>; visits: Visit[] };

const isObject = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const isApp = (app: unknown) =>
  isObject(app) && typeof app.name === 'string' && Number.isFinite(app.seconds) && isObject(app.hours) &&
  Object.values(app.hours).every(Number.isFinite) && isCategory(app.category);

const isVisit = (visit: unknown) =>
  isObject(visit) && typeof visit.app === 'string' && Number.isFinite(visit.start) && Number.isFinite(visit.end) &&
  (visit.link == null || typeof visit.link === 'string');

export function isDeviceDay(day: unknown): day is DeviceDay {
  return isObject(day) && typeof day.device === 'string' && isObject(day.apps) && Object.values(day.apps).every(isApp) &&
    Array.isArray(day.visits) && day.visits.every(isVisit);
}

/** Null for rows that are damaged or written by a newer version. */
export function unpack(data: string): DeviceDay | null {
  try {
    const bytes = Uint8Array.from(atob(data), (character) => character.charCodeAt(0));
    const day: unknown = JSON.parse(inflateRaw(bytes, { toText: true }));
    return isDeviceDay(day) ? day : null;
  } catch {
    return null;
  }
}

/** Raw DEFLATE without a zlib header, which is what Apple calls zlib. */
export function pack(day: DeviceDay): string {
  const json = JSON.stringify(day, (_, value) =>
    isObject(value) ? Object.fromEntries(Object.entries(value).sort(([a], [b]) => (a < b ? -1 : 1))) : value,
  );
  return btoa(deflateRaw(json).reduce((text, byte) => text + String.fromCharCode(byte), ''));
}
