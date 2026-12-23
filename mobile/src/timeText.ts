const two = (value: number) => String(value).padStart(2, '0');

/** "1:24:07" and "05:12", or "1h 24m" and "5m" without seconds. */
export function clock(time: number, showsSeconds: boolean): string {
  if (!showsSeconds) return short(time);
  const total = Math.floor(time), h = Math.floor(total / 3600), m = Math.floor((total % 3600) / 60), s = total % 60;
  return h > 0 ? `${h}:${two(m)}:${two(s)}` : `${two(m)}:${two(s)}`;
}

/** "1h 24m" or "5m". */
export function short(time: number): string {
  const total = Math.floor(time), h = Math.floor(total / 3600), m = Math.floor((total % 3600) / 60);
  return h > 0 ? `${h}h ${two(m)}m` : `${m}m`;
}

/** Like `short`, but "45s" under a minute. */
export const brief = (seconds: number) => (seconds < 60 ? `${seconds}s` : short(seconds));

/** "9:41 AM" or "09:41", as the region writes it. */
export const time = (secondsSince1970: number) =>
  new Date(secondsSince1970 * 1000).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' });

/** "9 AM" or "09", as the region writes it. */
export const hour = (secondsSince1970: number) =>
  new Date(secondsSince1970 * 1000).toLocaleTimeString(undefined, { hour: 'numeric' });
