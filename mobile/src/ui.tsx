import type { PropsWithChildren, ReactNode } from 'react';
import { Platform, Pressable, RefreshControl, ScrollView, StyleSheet, Text as NativeText, View, type TextProps } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import * as cache from './cache';
import { categoryColor, type Category } from './categories';
import { useSync } from './sync';
import { useTheme } from './theme';
import { dayKey, shiftDay } from './usage';

const sizes = { title: 32, number: 34, heading: 18, body: 16, small: 14 };

/** Follows the system's text size. */
export function Text({ kind = 'body', secondary, style, ...props }: TextProps & { kind?: keyof typeof sizes; secondary?: boolean }) {
  const theme = useTheme();
  return (
    <NativeText
      {...props}
      style={[
        { fontSize: sizes[kind], color: secondary ? theme.secondary : theme.text, fontVariant: ['tabular-nums'] },
        (kind === 'title' || kind === 'number') && styles.bold, kind === 'heading' && styles.heading, style,
      ]}
    />
  );
}

/** iOS keeps the content clear of the status bar and tab bar itself. `wide` content uses the full width of a tablet, everything else stays readable. */
export function Screen({ title, children, wide }: PropsWithChildren<{ title: string; wide?: ReactNode }>) {
  const theme = useTheme(), insets = useSafeAreaInsets(), top = Platform.OS === 'ios' ? 0 : insets.top, { isConnected, isSyncing, refresh } = useSync();
  return (
    <ScrollView
      style={{ backgroundColor: theme.background }}
      contentInsetAdjustmentBehavior="automatic"
      contentContainerStyle={{ paddingTop: top + 16, paddingBottom: 24, paddingLeft: insets.left + 16, paddingRight: insets.right + 16, gap: 16 }}
      keyboardShouldPersistTaps="handled"
      refreshControl={isConnected ? <RefreshControl refreshing={isSyncing} onRefresh={refresh} progressViewOffset={top} /> : undefined}>
      <View style={styles.readable}>
        <Text kind="title" accessibilityRole="header">{title}</Text>
      </View>
      {wide}
      <View style={styles.readable}>{children}</View>
    </ScrollView>
  );
}

export function Card({ children }: PropsWithChildren) {
  return <View style={[styles.card, { backgroundColor: useTheme().card }]}>{children}</View>;
}

export function Button({ title, onPress, disabled }: { title: string; onPress: () => void; disabled?: boolean }) {
  const theme = useTheme();
  return (
    <Pressable accessibilityRole="button" accessibilityState={{ disabled }} disabled={disabled} onPress={onPress}
      style={({ pressed }) => [styles.button, { opacity: disabled || pressed ? 0.5 : 1 }]}>
      <Text style={{ color: theme.tint, fontWeight: '600' }}>{title}</Text>
    </Pressable>
  );
}

export function Choices<T>({ options, value, onChange }: { options: { value: T; label: string }[]; value: T; onChange: (value: T) => void }) {
  const theme = useTheme();
  return (
    <View style={styles.choices} accessibilityRole="radiogroup">
      {options.map((option) => {
        const isOn = option.value === value;
        return (
          <Pressable key={option.label} accessibilityRole="radio" accessibilityState={{ checked: isOn }} onPress={() => onChange(option.value)}
            style={[styles.choice, { backgroundColor: isOn ? theme.text : theme.card }]}>
            <Text kind="small" style={{ color: isOn ? theme.background : theme.text, fontWeight: '600' }}>{option.label}</Text>
          </Pressable>
        );
      })}
    </View>
  );
}

/** Nothing to choose with one device. */
export function DevicePicker() {
  const { device, showDevice } = useSync(), today = dayKey(new Date());
  const names = new Map<string, string>();
  // Newest first, so a renamed device shows its new name.
  for (let back = 0; back < 30; back++) {
    for (const { id, day } of cache.daysOn(shiftDay(today, -back))) if (!names.has(id)) names.set(id, day.device);
  }
  if (names.size < 2) return null;
  const devices = [...names].map(([value, label]) => ({ value: value as string | null, label }));
  return <Choices options={[{ value: null, label: 'All' }, ...devices]} value={device} onChange={showDevice} />;
}

export function Dot({ category }: { category: Category }) {
  return <View style={[styles.dot, { backgroundColor: categoryColor[category] }]} />;
}

/** A colored name, its share as a bar, and its time. */
export function UsageRow({ name, category, seconds, longest, text }: { name: string; category: Category; seconds: number; longest: number; text: string }) {
  const theme = useTheme();
  return (
    <View accessible accessibilityLabel={`${name}, ${text}`} style={styles.usage}>
      <View style={styles.row}>
        <Dot category={category} />
        <Text style={styles.grow} numberOfLines={2}>{name}</Text>
        <Text secondary>{text}</Text>
      </View>
      <View style={[styles.track, { backgroundColor: theme.background }]}>
        <View style={{ height: 4, borderRadius: 2, backgroundColor: categoryColor[category], width: `${(100 * seconds) / Math.max(1, longest)}%` }} />
      </View>
    </View>
  );
}

/** How old the numbers are, and what went wrong. */
export function Freshness() {
  const { syncedAt, problem } = useSync(), theme = useTheme();
  if (!syncedAt && !problem) return null;
  const isToday = syncedAt && dayKey(syncedAt) === dayKey(new Date());
  const when = syncedAt?.toLocaleString(undefined, {
    ...(isToday ? {} : { month: 'short', day: 'numeric' }), hour: 'numeric', minute: '2-digit',
  });
  return (
    <View style={{ gap: 4 }}>
      {problem && <Text kind="small" style={{ color: theme.problem }}>{problem}</Text>}
      {when && <Text kind="small" secondary>{problem ? `Numbers from ${when}` : `Updated ${when}`}</Text>}
    </View>
  );
}

export function Empty({ text }: { text: string }) {
  const { isConnected } = useSync();
  if (isConnected === undefined) return null;
  return (
    <Card>
      <Text secondary>{isConnected ? text : 'Not connected yet. Open Settings and add your Notion token and page.'}</Text>
    </Card>
  );
}

export const styles = StyleSheet.create({
  bold: { fontWeight: '700' },
  heading: { fontWeight: '600' },
  readable: { width: '100%', maxWidth: 700, alignSelf: 'center', gap: 16 },
  card: { borderRadius: 14, padding: 16, gap: 14 },
  button: { minHeight: 44, justifyContent: 'center' },
  choices: { flexDirection: 'row', flexWrap: 'wrap', gap: 8 },
  choice: { minHeight: 44, borderRadius: 22, paddingHorizontal: 16, paddingVertical: 8, justifyContent: 'center' },
  row: { flexDirection: 'row', alignItems: 'center', gap: 10 },
  grow: { flex: 1 },
  usage: { gap: 6 },
  track: { height: 4, borderRadius: 2 },
  dot: { width: 10, height: 10, borderRadius: 3 },
});
