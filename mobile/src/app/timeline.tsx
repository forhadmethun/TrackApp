import { useState } from 'react';
import { Pressable, StyleSheet, Switch, View } from 'react-native';
import Svg, { Line, Rect, Text as SvgText } from 'react-native-svg';

import { categoryColor } from '@/categories';
import { useSync } from '@/sync';
import { useTheme } from '@/theme';
import { brief, hour, short, time } from '@/timeText';
import { Card, DevicePicker, Dot, Empty, Freshness, Screen, styles, Text } from '@/ui';
import { dayKey, noon, screenSeconds, shiftDay, timelineRows, visitList, type TimelineRow } from '@/usage';

export default function Timeline() {
  const today = dayKey(new Date());
  const [chosen, setChosen] = useState<string | null>(null);
  const [showsShort, setShowsShort] = useState(false);
  const day = chosen ?? today, days = useSync().daysOn(day).map((found) => found.day), rows = timelineRows(days);
  // Today stays today when the date changes while the app is open.
  const move = (by: number) => setChosen(shiftDay(day, by) >= today ? null : shiftDay(day, by));
  const title = noon(day).toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' });
  return (
    <Screen title="Timeline" wide={
      <>
        <View style={[styles.readable, styles.row]}>
          <Arrow label="Previous day" text="‹" onPress={() => move(-1)} />
          <Text kind="heading" style={[styles.grow, own.center]}>{title}</Text>
          <Arrow label="Next day" text="›" onPress={() => move(1)} disabled={day === today} />
        </View>
        {rows.length > 0 && <Card><Chart rows={rows} /></Card>}
      </>
    }>
      <DevicePicker />
      {rows.length === 0 ? <Empty text="No timeline for this day." /> : (
        <Card>
          <Text>{`${short(screenSeconds(days))} screen time`}</Text>
          <View style={styles.row}>
            <Text secondary style={styles.grow}>Show visits under a minute</Text>
            <Switch accessibilityLabel="Show visits under a minute" value={showsShort} onValueChange={setShowsShort} />
          </View>
          {visitList(days, showsShort ? 0 : 60).map((visit) => {
            const details = [visit.activity, visit.device].filter(Boolean).join(', '), length = brief(visit.end - visit.start);
            return (
              <View key={`${visit.device} ${visit.start}`} accessible style={styles.row}
                accessibilityLabel={`${time(visit.start)} to ${time(visit.end)}, ${visit.name}, ${details}, ${length}`}>
                <Dot category={visit.category} />
                <View style={styles.grow}>
                  <Text>{visit.name}</Text>
                  <Text kind="small" secondary>{`${time(visit.start)}   ${details}`}</Text>
                </View>
                <Text secondary>{length}</Text>
              </View>
            );
          })}
        </Card>
      )}
      <Freshness />
    </Screen>
  );
}

function Arrow({ label, text, onPress, disabled }: { label: string; text: string; onPress: () => void; disabled?: boolean }) {
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={label} accessibilityState={{ disabled }} disabled={disabled} onPress={onPress}
      style={[own.arrow, { opacity: disabled ? 0.3 : 1 }]}>
      <Text kind="title" style={{ color: useTheme().tint }}>{text}</Text>
    </Pressable>
  );
}

const barHeight = 18;

/** Whole hours from left to right, with a bar per app below its name, so long names fit on a phone. */
function Chart({ rows }: { rows: TimelineRow[] }) {
  const theme = useTheme(), [width, setWidth] = useState(0);
  const blocks = rows.flatMap((row) => row.blocks);
  const wholeHour = (seconds: number, up: number) => {
    const date = new Date(seconds * 1000);
    date.setMinutes(0, 0, 0);
    return date.getTime() / 1000 + up;
  };
  const from = wholeHour(Math.min(...blocks.map((block) => block.start)), 0);
  const to = wholeHour(Math.max(...blocks.map((block) => block.end)) - 1, 3600);
  const x = (seconds: number) => ((seconds - from) / (to - from)) * width;
  const hours = Array.from({ length: Math.round((to - from) / 3600) + 1 }, (_, index) => from + index * 3600);
  // Labels need about 50 points each.
  const step = Math.max(1, Math.ceil((50 * (hours.length - 1)) / Math.max(1, width)));
  return (
    <View onLayout={(event) => setWidth(event.nativeEvent.layout.width)} style={own.chart}>
      {width > 0 && (
        <>
          <Svg width={width} height={16} accessibilityElementsHidden importantForAccessibility="no-hide-descendants">
            {hours.slice(0, -1).map((at, index) => index % step === 0 && (
              <SvgText key={at} x={x(at)} y={12} fontSize={11} fill={theme.secondary}>{hour(at)}</SvgText>
            ))}
          </Svg>
          {rows.map((row) => {
            const total = brief(row.blocks.reduce((sum, block) => sum + block.end - block.start, 0));
            const devices = [...new Set(row.blocks.map((block) => block.device))].join(', ');
            return (
              <View key={row.id} style={own.app}>
                <View accessible accessibilityLabel={`${row.name}, ${devices}, ${total}`} style={styles.row}>
                  <Text kind="small" style={styles.grow} numberOfLines={1}>{row.name}</Text>
                  <Text kind="small" secondary numberOfLines={1}>{`${devices}   ${total}`}</Text>
                </View>
                <Svg width={width} height={barHeight}>
                  {hours.map((at) => <Line key={at} x1={x(at)} x2={x(at)} y1={0} y2={barHeight} stroke={theme.line} strokeWidth={0.5} />)}
                  {row.blocks.map((block) => (
                    // Short visits stay visible.
                    <Rect key={`${block.device} ${block.start}`} x={x(block.start)} width={Math.max(1.5, x(block.end) - x(block.start))}
                      y={2} height={barHeight - 4} rx={2} fill={categoryColor[block.category]} accessible
                      accessibilityLabel={`${row.name}, ${block.device}, ${time(block.start)} to ${time(block.end)}`} />
                  ))}
                </Svg>
              </View>
            );
          })}
        </>
      )}
    </View>
  );
}

const own = StyleSheet.create({
  center: { textAlign: 'center' },
  arrow: { minWidth: 44, minHeight: 44, alignItems: 'center', justifyContent: 'center' },
  chart: { gap: 10 },
  app: { gap: 2 },
});
