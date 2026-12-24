import type { DeviceDay } from '../deviceDay';

const day: DeviceDay = { device: 'Phone', apps: {}, visits: [] };
/** A new copy has nothing in memory, like after a relaunch. */
const relaunch = () => {
  let cache!: typeof import('../cache');
  jest.isolateModules(() => void (cache = require('../cache')));
  return cache;
};

test('days and state survive a relaunch, and clearing removes them', () => {
  const first = relaunch();
  first.save('2026-12-23', '0123456789ab', day);
  first.saveState({ fetchedUntil: 5, syncedAt: 6 });
  const second = relaunch();
  expect(second.daysOn('2026-12-23')).toEqual([{ id: '0123456789ab', day }]);
  expect(second.daysOn('2026-12-22')).toEqual([]);
  expect(second.state()).toEqual({ fetchedUntil: 5, syncedAt: 6 });
  second.clear();
  expect(relaunch().daysOn('2026-12-23')).toEqual([]);
  expect(relaunch().state()).toEqual({});
});
