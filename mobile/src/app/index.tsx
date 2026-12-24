import { useSync } from '@/sync';
import { brief, short } from '@/timeText';
import { Card, DevicePicker, Empty, Freshness, Screen, Text, UsageRow } from '@/ui';
import { appTotals, dayKey, deviceSeconds, screenSeconds } from '@/usage';

export default function Today() {
  const days = useSync().daysOn(dayKey(new Date())).map((found) => found.day), apps = appTotals(days);
  return (
    <Screen title="Today">
      <DevicePicker />
      {apps.length === 0 ? <Empty text="No time synced for today yet." /> : (
        <>
          <Card>
            <Text kind="number">{short(screenSeconds(days))}</Text>
            <Text secondary>screen time</Text>
            {days.length > 1 && <Text>{days.map((day) => `${day.device} ${short(deviceSeconds([day]))}`).join('   ')}</Text>}
          </Card>
          <Card>
            {apps.map((app) => <UsageRow key={app.id} {...app} longest={apps[0].seconds} text={brief(app.seconds)} />)}
          </Card>
        </>
      )}
      <Freshness />
    </Screen>
  );
}
