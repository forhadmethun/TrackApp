import { createContext, use, useCallback, useEffect, useRef, useState, type PropsWithChildren } from 'react';
import { AppState } from 'react-native';

import * as cache from './cache';
import type { DeviceDay } from './deviceDay';
import * as notion from './notion';

type Sync = {
  /** Undefined until it is known. */
  isConnected?: boolean;
  isSyncing: boolean;
  syncedAt?: Date;
  problem?: string;
  /** Null shows all devices. */
  device: string | null;
  showDevice(id: string | null): void;
  /** The chosen devices' copies of a day (yyyy-MM-dd). */
  daysOn(day: string): { id: string; day: DeviceDay }[];
  refresh(): Promise<void>;
  connect(token: string, page: string): Promise<void>;
  disconnect(): Promise<void>;
};

const Context = createContext<Sync | null>(null);

export function useSync(): Sync {
  const sync = use(Context);
  if (!sync) throw new Error('useSync needs a SyncProvider');
  return sync;
}

export function SyncProvider({ children }: PropsWithChildren) {
  const [isConnected, setConnected] = useState<boolean>();
  const [isSyncing, setSyncing] = useState(false);
  const [state, setState] = useState(cache.state);
  const [problem, setProblem] = useState<string>();
  const [device, showDevice] = useState<string | null>(null);
  const running = useRef<Promise<void>>(null);
  const tried = useRef(0);

  const refresh = useCallback(() => {
    running.current ??= (async () => {
      tried.current = Date.now();
      setSyncing(true);
      try {
        const { fetchedUntil } = cache.state();
        const newest = await notion.fetchDays(fetchedUntil ? new Date(fetchedUntil) : undefined);
        cache.saveState({ fetchedUntil: newest.getTime(), syncedAt: Date.now() });
        setProblem(undefined);
      } catch (error) {
        setProblem((error as Error).message);
      }
      setState(cache.state());
      setSyncing(false);
      running.current = null;
    })();
    return running.current;
  }, []);

  useEffect(() => {
    const open = async () => {
      const connected = await notion.isConnected();
      setConnected(connected);
      // At most once a minute, however often the app comes to the front.
      if (connected && Date.now() - tried.current > 60_000) await refresh();
    };
    void open();
    const subscription = AppState.addEventListener('change', (next) => {
      if (next === 'active') void open();
    });
    return () => subscription.remove();
  }, [refresh]);

  const connect = async (token: string, page: string) => {
    await notion.connect(token, page);
    setState(cache.state());
    setProblem(undefined);
    setConnected(true);
    void refresh();
  };

  const disconnect = async () => {
    // A running sync would save days again after they are cleared.
    await running.current;
    await notion.disconnect();
    setState({});
    setProblem(undefined);
    showDevice(null);
    setConnected(false);
  };

  return (
    <Context
      value={{
        isConnected, isSyncing, problem, device, showDevice, refresh, connect, disconnect,
        syncedAt: state.syncedAt ? new Date(state.syncedAt) : undefined,
        daysOn: (day) => cache.daysOn(day).filter((found) => device === null || found.id === device),
      }}>
      {children}
    </Context>
  );
}
