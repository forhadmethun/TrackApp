import { useColorScheme } from 'react-native';

const light = { text: '#000000', secondary: '#60646C', background: '#F2F2F7', card: '#FFFFFF', line: '#D8D8DC', tint: '#0A66D0', problem: '#C62828' };
const dark: typeof light = { text: '#FFFFFF', secondary: '#A9ADB5', background: '#000000', card: '#1C1C1E', line: '#38383A', tint: '#5AA9FF', problem: '#FF7B72' };

export type Theme = typeof light;
export const useTheme = () => (useColorScheme() === 'dark' ? dark : light);
