import { useState } from 'react';

import { categoryName } from '@/categories';
import { useSync } from '@/sync';
import { brief, short } from '@/timeText';
import { Card, Choices, DevicePicker, Empty, Freshness, Screen, Text, UsageRow } from '@/ui';
import { appTotals, categoryTotals, dayKey, screenSeconds, shiftDay } from '@/usage';

export default function Reports() {
  const [length, setLength] = useState(7);
  const sync = useSync(), today = dayKey(new Date());
  const perDay = Array.from({ length }, (_, back) => sync.daysOn(shiftDay(today, -back)).map((found) => found.day));
  const days = perDay.flat(), apps = appTotals(days), categories = categoryTotals(days);
  // Per day, because only devices in use at the same time overlap.
  const seconds = perDay.map(screenSeconds), total = seconds.reduce((sum, day) => sum + day, 0);
  const used = seconds.filter((day) => day > 0).length;
  return (
    <Screen title="Reports">
      <Choices options={[{ value: 7, label: 'Last 7 days' }, { value: 30, label: 'Last 30 days' }]} value={length} onChange={setLength} />
      <DevicePicker />
      {apps.length === 0 ? <Empty text="No time synced for these days yet." /> : (
        <>
          <Card>
            <Text kind="number">{short(total)}</Text>
            <Text secondary>{`${short(total / used)} a day on ${used} ${used === 1 ? 'day' : 'days'} with time`}</Text>
          </Card>
          <Card>
            <Text kind="heading" accessibilityRole="header">Categories</Text>
            {categories.map((item) => (
              <UsageRow key={item.category} {...item} name={categoryName(item.category)} longest={categories[0].seconds} text={brief(item.seconds)} />
            ))}
          </Card>
          <Card>
            <Text kind="heading" accessibilityRole="header">Apps</Text>
            {apps.map((app) => <UsageRow key={app.id} {...app} longest={apps[0].seconds} text={brief(app.seconds)} />)}
          </Card>
        </>
      )}
      <Freshness />
    </Screen>
  );
}
