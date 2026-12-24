import { brief, clock, short } from '../timeText';

test('the same text as on the Mac', () => {
  expect(clock(5047, true)).toBe('1:24:07');
  expect(clock(312, true)).toBe('05:12');
  expect(clock(5047, false)).toBe('1h 24m');
  expect(short(5047.9)).toBe('1h 24m');
  expect(short(3600)).toBe('1h 00m');
  expect(short(312)).toBe('5m');
  expect(short(0)).toBe('0m');
  expect(brief(45)).toBe('45s');
  expect(brief(60)).toBe('1m');
});
