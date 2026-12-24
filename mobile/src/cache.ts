import { Directory, File, Paths } from 'expo-file-system';

import { isDeviceDay, type DeviceDay } from './deviceDay';

/** Copy of the synced days, one file per device and day, so the app works offline. */
export type State = {
  /** Newest edit seen, by Notion's clock. Milliseconds since 1970. */
  fetchedUntil?: number;
  /** When Notion last answered, by this device's clock. */
  syncedAt?: number;
};

const folder = new Directory(Paths.document, 'days');
const stateFile = new File(Paths.document, 'sync-state.json');
/** Null if the device has no such day. */
const known = new Map<string, DeviceDay | null>();
let deviceIDs: string[] | undefined;

function read(file: File): unknown {
  try {
    return file.exists ? JSON.parse(file.textSync()) : null;
  } catch {
    return null;
  }
}

function devices(): string[] {
  deviceIDs ??= folder.exists ? folder.list().filter((entry) => entry instanceof Directory).map((entry) => entry.name).sort() : [];
  return deviceIDs;
}

/** Every device's copy of a day (yyyy-MM-dd). */
export function daysOn(day: string): { id: string; day: DeviceDay }[] {
  return devices().flatMap((id) => {
    const key = `${id}/${day}`;
    if (!known.has(key)) {
      const found = read(new File(folder, id, `${day}.json`));
      known.set(key, isDeviceDay(found) ? found : null);
    }
    const value = known.get(key);
    return value ? [{ id, day: value }] : [];
  });
}

export function save(day: string, id: string, value: DeviceDay) {
  if (!devices().includes(id)) {
    new Directory(folder, id).create({ intermediates: true, idempotent: true });
    deviceIDs = [...devices(), id].sort();
  }
  new File(folder, id, `${day}.json`).write(JSON.stringify(value));
  known.set(`${id}/${day}`, value);
}

export const state = () => (read(stateFile) ?? {}) as State;

export const saveState = (value: State) => stateFile.write(JSON.stringify(value));

export function clear() {
  if (folder.exists) folder.delete();
  saveState({});
  known.clear();
  deviceIDs = [];
}
