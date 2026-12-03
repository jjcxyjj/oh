export interface AudioStats {
  durationSec: number;
  rmsDb: number;
  peak: number;
  clipped: number;
  bytes: number;
  waveform: number[];
}

export interface DeviceCapabilities {
  eq: boolean;
  separation: boolean;
  mixer: boolean;
  soundField: boolean;
  noiseReduction: boolean;
}

export interface RenderReport {
  paths: string[];
  labels: string[];
  stats: AudioStats[];
  elapsedMs: number;
}

export const run: (
  inputA: string,
  inputB: string,
  outputPrefix: string,
  mode: number,
  preset: number,
  gainA: number,
  gainB: number,
  soundFieldType?: number,
  cascadeEq?: boolean
) => Promise<RenderReport>;

export const checkCapabilities: () => DeviceCapabilities;

export const analyzeAudio: (filePath: string, bins?: number) => Promise<AudioStats>;

export const generateRhythm: (outputPath: string, durationSec?: number) => Promise<AudioStats>;
