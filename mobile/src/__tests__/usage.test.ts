import fixture from '../../../Tests/Fixtures/device-days.json';
import type { DeviceDay, Visit } from '../deviceDay';
import { appTotals, categoryTotals, dayKey, screenSeconds, shiftDay, timelineRows, visitList } from '../usage';

const days = fixture.days as unknown as DeviceDay[];
const start = days[0].visits[0].start;

test('the tests run in the time zone of the fixture', () => {
  expect(Intl.DateTimeFormat().resolvedOptions().timeZone).toBe(fixture.timeZone);
  expect(dayKey(new Date(start * 1000))).toBe(fixture.day);
});

test('totals match the Mac', () => {
  expect(Object.fromEntries(appTotals(days).map((app) => [app.id, app.seconds]))).toEqual(fixture.appSeconds);
  expect(appTotals(days).map((app) => app.name)).toEqual(['Google Chrome', 'Video', 'Editor']);
  expect(screenSeconds(days)).toBe(fixture.screenSeconds);
  expect(screenSeconds([])).toBe(0);
});

test('three devices at once count once', () => {
  const day = (device: string): DeviceDay => ({
    device,
    apps: { a: { name: 'A', seconds: 60, hours: {}, category: 'other' } },
    visits: [{ app: 'a', start, end: start + 60 }],
  });
  expect(screenSeconds([day('1'), day('2'), day('3')])).toBe(60);
});

test('websites count for their own category', () => {
  expect(categoryTotals(days)).toEqual([
    { category: 'coding', seconds: 2400 },
    { category: 'other', seconds: 1500 },
    { category: 'browsing', seconds: 300 },
  ]);
});

test('the timeline has a row per app, the longest first', () => {
  const rows = timelineRows(days);
  expect(rows.map((row) => row.name)).toEqual(['Google Chrome', 'Video', 'Editor']);
  expect(rows[0].blocks).toEqual([
    { start, end: start + 1800, device: 'Test Mac', category: 'coding' },
    { start: start + 1200, end: start + 1500, device: 'Test Phone', category: 'browsing' },
  ]);
});

test('the list joins visits that only short ones interrupt', () => {
  const visit = (app: string, from: number, to: number, link?: string): Visit =>
    link ? { app, start: start + from, end: start + to, link } : { app, start: start + from, end: start + to };
  const day: DeviceDay = {
    device: 'D',
    apps: { a: { name: 'A', seconds: 1, hours: {}, category: 'coding' } },
    visits: [visit('a', 0, 100), visit('b', 100, 110), visit('a', 110, 200), visit('a', 200, 300, '#browsing#news.com')],
  };
  expect(visitList([day], 60).map((v) => [v.name, v.activity, v.start - start, v.end - start])).toEqual([
    ['A', undefined, 0, 200],
    ['A', 'news.com', 200, 300],
  ]);
  expect(visitList([day], 0)).toHaveLength(4);
});

test('days move over months and clock changes', () => {
  expect(shiftDay('2026-12-31', 1)).toBe('2027-01-01');
  expect(shiftDay('2026-03-01', -1)).toBe('2026-02-28');
});
