import { DarkTheme, DefaultTheme, ThemeProvider } from 'expo-router';
import { NativeTabs } from 'expo-router/native-tabs';
import { StatusBar } from 'expo-status-bar';
import { useColorScheme } from 'react-native';

import { SyncProvider } from '@/sync';
import { useTheme } from '@/theme';

export default function Layout() {
  const theme = useTheme();
  return (
    <ThemeProvider value={useColorScheme() === 'dark' ? DarkTheme : DefaultTheme}>
      <StatusBar style="auto" />
      <SyncProvider>
        <NativeTabs tintColor={theme.tint}>
          <NativeTabs.Trigger name="index">
            <NativeTabs.Trigger.Label>Today</NativeTabs.Trigger.Label>
            <NativeTabs.Trigger.Icon sf="hourglass" md="hourglass_empty" />
          </NativeTabs.Trigger>
          <NativeTabs.Trigger name="timeline">
            <NativeTabs.Trigger.Label>Timeline</NativeTabs.Trigger.Label>
            <NativeTabs.Trigger.Icon sf="calendar.day.timeline.left" md="view_timeline" />
          </NativeTabs.Trigger>
          <NativeTabs.Trigger name="reports">
            <NativeTabs.Trigger.Label>Reports</NativeTabs.Trigger.Label>
            <NativeTabs.Trigger.Icon sf="chart.bar" md="bar_chart" />
          </NativeTabs.Trigger>
          <NativeTabs.Trigger name="settings">
            <NativeTabs.Trigger.Label>Settings</NativeTabs.Trigger.Label>
            <NativeTabs.Trigger.Icon sf="gearshape" md="settings" />
          </NativeTabs.Trigger>
        </NativeTabs>
      </SyncProvider>
    </ThemeProvider>
  );
}
