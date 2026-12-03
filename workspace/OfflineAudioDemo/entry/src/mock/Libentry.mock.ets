// Previewer 不能运行 AudioSuite，明确拒绝，禁止伪造算法成功。
const NativeMock: Record<string, Object> = {
  'run': async (): Promise<void> => {
    throw new Error('Previewer 不支持 AudioSuite，请在模拟器或鸿蒙真机运行');
  },
  'checkCapabilities': (): Record<string, boolean> => {
    return {
      'eq': false,
      'separation': false,
      'mixer': false,
      'soundField': false,
      'noiseReduction': false
    };
  },
  'analyzeAudio': async (): Promise<Record<string, Object>> => {
    return {
      'durationSec': 0,
      'rmsDb': -96,
      'peak': 0,
      'clipped': 0,
      'bytes': 0,
      'waveform': []
    };
  },
  'generateRhythm': async (): Promise<Record<string, Object>> => {
    return {
      'durationSec': 0,
      'rmsDb': -96,
      'peak': 0,
      'clipped': 0,
      'bytes': 0,
      'waveform': []
    };
  }
};
export default NativeMock;
