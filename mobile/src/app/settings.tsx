import { useState } from 'react';
import { ActivityIndicator, Alert, Linking, StyleSheet, TextInput, type TextInputProps } from 'react-native';

import { useSync } from '@/sync';
import { useTheme } from '@/theme';
import { Button, Card, Freshness, Screen, Text } from '@/ui';

export default function Settings() {
  const { isConnected } = useSync();
  return <Screen title="Settings">{isConnected === undefined ? null : isConnected ? <Connected /> : <Connect />}</Screen>;
}

function Connect() {
  const { connect } = useSync(), theme = useTheme();
  const [token, setToken] = useState(''), [page, setPage] = useState('');
  const [isConnecting, setConnecting] = useState(false), [problem, setProblem] = useState<string>();
  const submit = async () => {
    setConnecting(true);
    setProblem(undefined);
    try {
      await connect(token.trim(), page);
    } catch (error) {
      setProblem((error as Error).message);
      setConnecting(false);
    }
  };
  return (
    <>
      <Card>
        <Text kind="heading" accessibilityRole="header">Connect to Notion</Text>
        <Field label="Notion token" value={token} onChangeText={setToken} secureTextEntry />
        <Field label="Page link" value={page} onChangeText={setPage} keyboardType="url" />
        {problem && <Text style={{ color: theme.problem }} accessibilityRole="alert">{problem}</Text>}
        {isConnecting ? <ActivityIndicator /> : <Button title="Connect" onPress={submit} disabled={!token.trim() || !page.trim()} />}
      </Card>
      <Card>
        <Text secondary>Use the same token and page as in TrackApp on your Mac, under Settings, Sync. The Mac has to be connected first.</Text>
        <Button title="Open Notion connections" onPress={() => void Linking.openURL('https://app.notion.com/developers/connections')} />
      </Card>
    </>
  );
}

function Field({ label, ...props }: TextInputProps & { label: string }) {
  const theme = useTheme();
  return (
    <>
      <Text kind="small" secondary>{label}</Text>
      <TextInput {...props} accessibilityLabel={label} autoCapitalize="none" autoCorrect={false}
        style={[own.field, { color: theme.text, borderColor: theme.line, backgroundColor: theme.background }]} />
    </>
  );
}

function Connected() {
  const { isSyncing, refresh, disconnect } = useSync();
  const ask = () =>
    Alert.alert('Disconnect from Notion?', 'This removes the token and the saved days from this device. Notion keeps its tables.', [
      { text: 'Cancel', style: 'cancel' },
      { text: 'Disconnect', style: 'destructive', onPress: () => void disconnect() },
    ]);
  return (
    <Card>
      <Text kind="heading" accessibilityRole="header">Notion</Text>
      {isSyncing ? <Text secondary>Syncing</Text> : <Freshness />}
      <Button title="Sync now" onPress={() => void refresh()} disabled={isSyncing} />
      <Button title="Disconnect" onPress={ask} />
    </Card>
  );
}

const own = StyleSheet.create({ field: { minHeight: 44, borderWidth: 1, borderRadius: 10, paddingHorizontal: 12, fontSize: 16 } });
