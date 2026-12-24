import { deflateRaw } from 'pako';

import fixture from '../../../Tests/Fixtures/device-days.json';
import { pack, unpack, type DeviceDay } from '../deviceDay';

const sample =
  'ZY7BCsIwEER/pWyvoUQES3P1BwS9iYeYrG2wzZYktkjJv7stggf3tOy82ZkF9DhGUAsYGiree6zO+qGD2246YUvhDQrugebofAsCOnqFzbKToPZSQAPqILMArwdk9OsXENGQt4w2MrNscXJmBS4YU3HqyCNDk4suMXNd1iqs/hURgN6C2tVNLXkaTuydfzJaGrLcqTySxSLwe5zX2KRD+vFS5lv+AA==';

const packed = (value: unknown) => btoa(String.fromCharCode(...deflateRaw(JSON.stringify(value))));

test('reads what the Mac writes', () => {
  expect(unpack(sample)).toEqual({
    apps: { 'com.apple.Safari': { category: 'browsing', hours: { '10': 30, '9': 60 }, name: 'Safari', seconds: 90 } },
    device: 'Test Phone',
    visits: [{ app: 'com.apple.Safari', end: 1797000090, link: '#coding#Code review', start: 1797000000 }],
  });
});

test('a day survives packing', () => {
  for (const day of fixture.days as unknown as DeviceDay[]) expect(unpack(pack(day))).toEqual(day);
  const names = { device: 'Büro 🎧', apps: {}, visits: [] };
  expect(unpack(pack(names))).toEqual(names);
});

test('keys are sorted, so the same day is always the same text', () => {
  const app = { name: 'A', seconds: 1, hours: { '9': 1, '10': 1 }, category: 'other' } as const;
  expect(pack({ device: 'D', apps: { b: app, a: app }, visits: [] })).toBe(pack({ visits: [], apps: { a: app, b: app }, device: 'D' }));
});

test.each([
  ['empty', ''],
  ['not base64', '%%%'],
  ['not compressed', btoa('hello')],
  ['cut off', sample.slice(0, 100)],
  ['not JSON', btoa(String.fromCharCode(...deflateRaw('{"apps":')))],
  ['null', packed(null)],
  ['no apps', packed({ device: 'D', visits: [] })],
  ['a list as apps', packed({ device: 'D', apps: [], visits: [] })],
  ['a visit without an end', packed({ device: 'D', apps: {}, visits: [{ app: 'a', start: 1 }] })],
  ['an unknown category', packed({ device: 'D', apps: { a: { name: 'A', seconds: 1, hours: {}, category: 'games' } }, visits: [] })],
])('a row that is %s gives null', (_, data) => {
  expect(unpack(data)).toBeNull();
});
