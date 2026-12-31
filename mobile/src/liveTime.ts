import { requireOptionalNativeModule } from 'expo';

export type LiveSession = { app: string; start: number; end: number; isOpen: boolean };

/** In `app-intents`. Null on Android and in tests. */
export const liveTime = requireOptionalNativeModule<{
  sessions(): Promise<LiveSession[]>;
  bannersAllowed(): Promise<boolean>;
  askForBanners(): Promise<boolean>;
}>('LiveTimeModule');
