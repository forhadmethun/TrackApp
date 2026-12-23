import { isCategory, type Category } from './categories';
import type { DeviceDay, Visit } from './deviceDay';

export type AppTotal = { id: string; name: string; category: Category; seconds: number };
export type Block = { start: number; end: number; device: string; category: Category };
export type TimelineRow = { id: string; name: string; blocks: Block[] };
export type ListedVisit = Block & { name: string; activity?: string };

/** The local day, yyyy-MM-dd. */
export function dayKey(date: Date): string {
  const two = (value: number) => String(value).padStart(2, '0');
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}`;
}

/** Noon of a day, so a clock change can't shift it. */
export function noon(day: string): Date {
  const [year, month, date] = day.split('-').map(Number);
  return new Date(year, month - 1, date, 12);
}

export function shiftDay(day: string, days: number): string {
  const date = noon(day);
  date.setDate(date.getDate() + days);
  return dayKey(date);
}

const sum = (values: number[]) => values.reduce((total, value) => total + value, 0);
const longestFirst = <T extends { seconds: number }>(items: T[]) => items.sort((a, b) => b.seconds - a.seconds);

function activity(link: string): { category: Category; name: string } {
  const [, category, ...name] = link.split('#');
  return { category: isCategory(category) ? category : 'other', name: name.join('#') };
}

export function appTotals(days: DeviceDay[]): AppTotal[] {
  const totals = new Map<string, AppTotal>();
  for (const day of days) {
    for (const [id, app] of Object.entries(day.apps)) {
      const total = totals.get(id);
      if (total) total.seconds += app.seconds;
      else totals.set(id, { id, name: app.name, category: app.category, seconds: app.seconds });
    }
  }
  return longestFirst([...totals.values()]);
}

/** Time on websites counts for their category, the rest of an app's time for its own. */
export function categoryTotals(days: DeviceDay[]): { category: Category; seconds: number }[] {
  const totals = new Map<Category, number>();
  const add = (category: Category, seconds: number) => totals.set(category, (totals.get(category) ?? 0) + seconds);
  for (const day of days) {
    const linked = new Map<string, number>();
    for (const visit of day.visits) {
      if (!visit.link) continue;
      add(activity(visit.link).category, visit.end - visit.start);
      linked.set(visit.app, (linked.get(visit.app) ?? 0) + visit.end - visit.start);
    }
    for (const [id, app] of Object.entries(day.apps)) add(app.category, Math.max(0, app.seconds - (linked.get(id) ?? 0)));
  }
  return longestFirst([...totals].map(([category, seconds]) => ({ category, seconds }))).filter((total) => total.seconds > 0);
}

/** Time on several devices at once counts once. */
export function screenSeconds(days: DeviceDay[]): number {
  const changes = days.flatMap((day) => day.visits).flatMap((visit) => [[visit.start, 1], [visit.end, -1]]);
  changes.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  let overlap = 0, active = 0, last = 0;
  for (const [time, change] of changes) {
    if (active > 1) overlap += (time - last) * (active - 1);
    active += change;
    last = time;
  }
  return deviceSeconds(days) - overlap;
}

/** Time on several devices at once counts for each. */
export const deviceSeconds = (days: DeviceDay[]) => sum(days.flatMap((day) => Object.values(day.apps).map((app) => app.seconds)));

const names = (days: DeviceDay[]) => new Map(appTotals(days).map((app) => [app.id, app.name]));

const category = (day: DeviceDay, visit: Visit): Category =>
  visit.link ? activity(visit.link).category : (day.apps[visit.app]?.category ?? 'other');

/** Joins visits of one device to the same app and activity. */
function join(visits: Visit[], canJoin: (gap: number) => boolean): Visit[] {
  return visits.reduce<Visit[]>((list, visit) => {
    const last = list.at(-1);
    if (last && last.app === visit.app && last.link === visit.link && canJoin(visit.start - last.end)) {
      list[list.length - 1] = { ...last, end: visit.end };
    } else list.push(visit);
    return list;
  }, []);
}

export function timelineRows(days: DeviceDay[]): TimelineRow[] {
  const rows = new Map<string, TimelineRow>(), named = names(days);
  for (const day of days) {
    for (const visit of join(day.visits, (gap) => gap === 0)) {
      const row = rows.get(visit.app) ?? { id: visit.app, name: named.get(visit.app) ?? visit.app, blocks: [] };
      rows.set(visit.app, row);
      row.blocks.push({ start: visit.start, end: visit.end, device: day.device, category: category(day, visit) });
    }
  }
  const seconds = (row: TimelineRow) => sum(row.blocks.map((block) => block.end - block.start));
  return [...rows.values()].sort((a, b) => seconds(b) - seconds(a));
}

/** The day in order, without visits shorter than `minimum` seconds. */
export function visitList(days: DeviceDay[], minimum: number): ListedVisit[] {
  const named = names(days);
  return days
    .flatMap((day) => {
      const joined = join(day.visits, (gap) => gap === 0).filter((visit) => visit.end - visit.start >= minimum);
      return join(joined, (gap) => gap === 0 || gap < minimum).map((visit) => ({
        start: visit.start, end: visit.end, device: day.device, category: category(day, visit),
        name: named.get(visit.app) ?? visit.app, activity: visit.link ? activity(visit.link).name : undefined,
      }));
    })
    .sort((a, b) => a.start - b.start);
}
