// SPDX-License-Identifier: Apache-2.0
// 仿网页版实验室风格的原生 AudioSuite 离线编创工作台（支持 7 大官方任务）。
import engine, { AudioStats, DeviceCapabilities } from 'libentry.so';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { EqCurveChart, WaveformChart } from './AudioCharts';

interface TaskMeta {
  kicker: string;
  name: string;
  title: string;
  desc: string;
  diagram: Resource;
  diagramCaption: string;
  effectText: string;
  outputText: string;
  notice: string;
}

interface PresetOption {
  index: number;
  icon: string;
  name: string;
  desc: string;
}

interface SoundFieldOption {
  id: number;
  name: string;
  desc: string;
}

interface OutputCardItem {
  path: string;
  label: string;
  stat: AudioStats;
}

const TASK_METAS: TaskMeta[] = [
  {
    kicker: '01 / EQUALIZER',
    name: '均衡器',
    title: '塑造音色，保留完整声音',
    desc: '调用原生 EFFECT_NODE_TYPE_EQUALIZER，以十个频段控制低频厚度、中频人声与高频明亮度。',
    diagram: $r('app.media.huawei_basic'),
    diagramCaption: '华为官网 · 基础离线编辑管线',
    effectText: '10 段原生均衡器节点调整频响，不改变声道与路数。',
    outputText: '单路输出 48kHz 双声道 WAV。',
    notice: '“人声清晰”属于频段增益预设，不是音源分离；所有计算均由系统 libohaudiosuite.so 完成。'
  },
  {
    kicker: '02 / SOURCE SEPARATION',
    name: '音源分离',
    title: '将一段声音，拆成两路结果',
    desc: '调用原生多输出分离节点，通过 MultiRenderFrame 同步提取人声与背景伴奏。',
    diagram: $r('app.media.huawei_separation'),
    diagramCaption: '华为官网 · 音源分离双输出管线',
    effectText: 'EFFECT_MULTII_OUTPUT_NODE_TYPE_AUDIO_SEPARATION 一进两出。',
    outputText: '同时生成「分离人声」与「分离背景声」两份 WAV。',
    notice: '官方音源分离依赖端侧 NPU，模拟器通常不支持该节点；真机环境可完整运行。'
  },
  {
    kicker: '03 / AUDIO MIXING',
    name: '双素材混音',
    title: '两份素材，混成一个作品',
    desc: '为素材 A 与素材 B 分别配置输入增益，经原生 EFFECT_NODE_TYPE_AUDIO_MIXER 合成。',
    diagram: $r('app.media.huawei_cascade'),
    diagramCaption: '华为官网 · 双输入混音拓扑',
    effectText: '两路独立输入节点直接汇入原生混音节点。',
    outputText: '输出单路立体声混合 WAV。',
    notice: '可点击“一键生成节奏素材 B”直接测试，或导入本机 48kHz 双声道 PCM16 WAV。'
  },
  {
    kicker: '04 / CASCADED PROCESSING',
    name: '节点级联',
    title: '把多个处理步骤，连成一条管线',
    desc: '素材 A 依次经过可选 EQ 与原生声场节点，再与素材 B 汇入混音节点完成一站式离线渲染。',
    diagram: $r('app.media.huawei_cascade'),
    diagramCaption: '华为官网 · 级联离线编辑管线',
    effectText: '支持按官网原图仅走声场，或勾选前置 EQ 形成三级串联。',
    outputText: '输出级联处理后的立体声 WAV。',
    notice: '关闭“声场前加入 EQ”即与华为官网级联示意图完全一致。'
  },
  {
    kicker: '05 / SEPARATE & REMIX',
    name: '分离重混',
    title: '先拆开，再决定如何重新组合',
    desc: '第一阶段分离人声与背景；第二阶段对人声施加 EQ 与声场后，按新增益与背景重新混音。',
    diagram: $r('app.media.huawei_separation'),
    diagramCaption: '华为官网 · 两阶段分离重混管线',
    effectText: '分离节点仅可直连输出，因此自动串联两条原生管线完成重混。',
    outputText: '保留分离人声、分离背景声、最终重混三份可试听 WAV。',
    notice: '本任务自动使用第一阶段分离结果作为重混输入，无需额外导入素材 B（依赖 NPU）。'
  },
  {
    kicker: '06 / NOISE REDUCTION',
    name: '底噪抑制',
    title: '端侧自适应降噪，提升语音清晰度',
    desc: '调用原生 EFFECT_NODE_TYPE_NOISE_REDUCTION 节点，智能抑制环境背景噪声并保留人声细节。',
    diagram: $r('app.media.huawei_basic'),
    diagramCaption: '华为官网 · 基础离线编辑管线（降噪节点）',
    effectText: '原生降噪节点无需手工标定噪声段，接入管线即自动生效。',
    outputText: '输出单路降噪后的 48kHz 双声道 WAV。',
    notice: '已补齐华为官方 API 22+ 原生降噪能力，直接调用系统底层降噪算法。'
  },
  {
    kicker: '07 / SOUND FIELD',
    name: '声场调节',
    title: '切换四种官方声场，重塑空间听感',
    desc: '独立调用原生 EFFECT_NODE_TYPE_SOUND_FIELD 节点，自由体验前置、宏大、聆听、宽广四种声场。',
    diagram: $r('app.media.huawei_basic'),
    diagramCaption: '华为官网 · 基础离线编辑管线（声场节点）',
    effectText: '通过 OH_AudioSuiteEngine_SetSoundFieldType 切换官方空间算法。',
    outputText: '输出单路空间声场处理后的 WAV。',
    notice: '已补齐官方全部 4 种 OH_SoundFieldType 枚举，与系统底层声场模型一一对应。'
  }
];

const EQ_PRESET_OPTIONS: PresetOption[] = [
  { index: 0, icon: '—', name: '原声直通', desc: '全频段 0 dB 参考基准' },
  { index: 1, icon: '◈', name: '人声清晰', desc: '削减低频浑浊，突出中高频' },
  { index: 2, icon: '◉', name: '低频温暖', desc: '增强 31–250Hz 厚度感' }
];

const SOUND_FIELD_OPTIONS: SoundFieldOption[] = [
  { id: 1, name: '前置声场', desc: '声音集中前方，聚焦人声' },
  { id: 2, name: '宏大声场', desc: '拓宽空间范围，宏大开阔' },
  { id: 3, name: '聆听声场', desc: '拉近听感距离，贴耳临场' },
  { id: 4, name: '宽广声场', desc: '扩展左右宽度，横向包围' }
];

@Component
export struct OfflineTask {
  @Prop @Watch('onModeChange') mode: number = 0;

  @State preset: number = 1;
  @State soundFieldType: number = 1;
  @State cascadeEq: boolean = true;
  @State gainA: number = 0.7;
  @State gainB: number = 0.3;

  @State inputLabel: string = '内置官方 48kHz PCM';
  @State secondLabel: string = '未就绪（可一键生成节奏）';
  @State statA: AudioStats | null = null;
  @State statB: AudioStats | null = null;

  @State outputs: OutputCardItem[] = [];
  @State busy: boolean = false;
  @State status: string = '正在初始化内置音频…';
  @State showDiagram: boolean = true;
  @State showLog: boolean = false;
  @State logs: string[] = [];

  @State capsLoaded: boolean = false;
  @State caps: DeviceCapabilities = {
    eq: true,
    separation: true,
    mixer: true,
    soundField: true,
    noiseReduction: true
  };

  @State playingPath: string = '';
  @State isPlaying: boolean = false;
  @State playPositionMs: number = 0;
  @State playDurationMs: number = 1;

  private inputPath: string = '';
  private originalWavPath: string = '';
  private secondPath: string = '';
  private lastCreatedPaths: string[] = [];
  private player: media.AVPlayer | undefined = undefined;
  private playingFile: fs.File | undefined = undefined;

  private getMeta(): TaskMeta {
    const idx = this.mode >= 0 && this.mode < TASK_METAS.length ? this.mode : 0;
    return TASK_METAS[idx];
  }

  private appendLog(msg: string): void {
    const now = new Date();
    const hh = now.getHours().toString().padStart(2, '0');
    const mm = now.getMinutes().toString().padStart(2, '0');
    const ss = now.getSeconds().toString().padStart(2, '0');
    const next = this.logs.slice(-30);
    next.push(`${hh}:${mm}:${ss}  ${msg}`);
    this.logs = next;
  }

  private isCurrentModeSupported(): boolean {
    if (!this.capsLoaded) {
      return true;
    }
    if (this.mode === 0) {
      return this.caps.eq;
    }
    if (this.mode === 1) {
      return this.caps.separation;
    }
    if (this.mode === 2) {
      return this.caps.mixer;
    }
    if (this.mode === 3) {
      return this.caps.mixer && this.caps.soundField && (!this.cascadeEq || this.caps.eq);
    }
    if (this.mode === 4) {
      return this.caps.separation && this.caps.eq && this.caps.soundField && this.caps.mixer;
    }
    if (this.mode === 5) {
      return this.caps.noiseReduction;
    }
    return this.caps.soundField;
  }

  private getChainText(): string {
    if (this.mode === 0) {
      return '输入 A → 原生 10 段 EQ → 输出 WAV';
    }
    if (this.mode === 1) {
      return '输入 A → 原生音源分离 (MultiRenderFrame) → 人声 + 背景声';
    }
    if (this.mode === 2) {
      return `输入 A (×${this.gainA.toFixed(2)}) + 输入 B (×${this.gainB.toFixed(2)}) → 原生混音 → 输出 WAV`;
    }
    if (this.mode === 3) {
      const eqStep = this.cascadeEq ? 'EQ → ' : '';
      return `输入 A → ${eqStep}原生声场 → 与输入 B 混音 → 输出 WAV`;
    }
    if (this.mode === 4) {
      return '阶段 1：分离人声/背景；阶段 2：人声 → EQ → 声场 → 与背景重混';
    }
    if (this.mode === 5) {
      return '输入 A → 原生自适应底噪抑制 → 输出 WAV';
    }
    return '输入 A → 原生声场渲染 → 输出 WAV';
  }

  private formatTime(ms: number): string {
    const totalSec = Math.max(0, Math.floor(ms / 1000));
    const m = Math.floor(totalSec / 60);
    const s = totalSec % 60;
    return `${m}:${s.toString().padStart(2, '0')}`;
  }

  private formatBytes(bytes: number): string {
    if (bytes >= 1024 * 1024) {
      return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
    }
    return `${(bytes / 1024).toFixed(1)} KB`;
  }

  private onModeChange(): void {
    this.stop();
    this.invalidate();
    this.appendLog(`切换任务：${this.getMeta().name}`);
  }

  aboutToAppear(): void {
    this.detectCapabilities();
    this.initBuiltInAudio();
  }

  aboutToDisappear(): void {
    this.stop();
  }

  private detectCapabilities(): void {
    try {
      this.caps = engine.checkCapabilities();
      this.capsLoaded = true;
      this.appendLog(
        `设备节点检测：EQ=${this.caps.eq ? '✓' : '×'} 分离=${this.caps.separation ? '✓' : '×'} ` +
        `混音=${this.caps.mixer ? '✓' : '×'} 声场=${this.caps.soundField ? '✓' : '×'} 降噪=${this.caps.noiseReduction ? '✓' : '×'}`
      );
    } catch (e) {
      this.capsLoaded = false;
      this.appendLog('节点能力检测跳过：' + String(e));
    }
  }

  private async initBuiltInAudio(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.inputPath = ctx.filesDir + '/source.pcm';
      this.originalWavPath = ctx.filesDir + '/original.wav';

      let needExtract = true;
      try {
        const sPcm = fs.statSync(this.inputPath);
        const sWav = fs.statSync(this.originalWavPath);
        if (sPcm.size > 0 && sWav.size === sPcm.size + 44) {
          needExtract = false;
        }
      } catch (_ignored) {
        needExtract = true;
      }

      if (needExtract) {
        const bytes = ctx.resourceManager.getRawFileContentSync('S16LE_2_48000.pcm');
        const pcm = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
        const f = fs.openSync(this.inputPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        try {
          fs.writeSync(f.fd, pcm);
        } finally {
          fs.closeSync(f);
        }
        const wav = new ArrayBuffer(44 + bytes.byteLength);
        const v = new DataView(wav);
        const header = 'RIFF    WAVEfmt ';
        for (let i = 0; i < header.length; i++) {
          v.setUint8(i, header.charCodeAt(i));
        }
        v.setUint32(4, bytes.byteLength + 36, true);
        v.setUint32(16, 16, true);
        v.setUint16(20, 1, true);
        v.setUint16(22, 2, true);
        v.setUint32(24, 48000, true);
        v.setUint32(28, 192000, true);
        v.setUint16(32, 4, true);
        v.setUint16(34, 16, true);
        v.setUint32(36, 0x61746164, true);
        v.setUint32(40, bytes.byteLength, true);
        new Uint8Array(wav).set(bytes, 44);
        const w = fs.openSync(this.originalWavPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        try {
          fs.writeSync(w.fd, wav);
        } finally {
          fs.closeSync(w);
        }
      }

      const stat = await engine.analyzeAudio(this.originalWavPath, 72);
      this.statA = stat;
      this.status = `素材 A 已就绪 · ${stat.durationSec.toFixed(1)} 秒 · 48kHz / 2ch`;
      this.appendLog(`初始化内置官方 PCM 完成（${stat.durationSec.toFixed(2)}s，RMS ${stat.rmsDb.toFixed(1)} dBFS）`);
    } catch (e) {
      this.status = '初始化失败：' + String(e);
      this.appendLog('初始化失败：' + String(e));
      this.inputPath = '';
    }
  }

  private cleanupLastOutputs(): void {
    for (let i = 0; i < this.lastCreatedPaths.length; i++) {
      try {
        fs.unlinkSync(this.lastCreatedPaths[i]);
      } catch (_ignored) {
      }
    }
    this.lastCreatedPaths = [];
  }

  private invalidate(): void {
    this.outputs = [];
    this.status = '参数或素材已更新，点击下方按钮运行原生算法';
  }

  private async stop(): Promise<void> {
    this.isPlaying = false;
    this.playingPath = '';
    this.playPositionMs = 0;
    try {
      if (this.player) {
        await this.player.release();
      }
    } catch (_ignored) {
    } finally {
      this.player = undefined;
    }
    try {
      if (this.playingFile) {
        fs.closeSync(this.playingFile);
      }
    } catch (_ignored) {
    } finally {
      this.playingFile = undefined;
    }
  }

  private async togglePlay(path: string, durationSec: number): Promise<void> {
    if (this.playingPath === path && this.isPlaying) {
      await this.stop();
      return;
    }
    try {
      await this.stop();
      const p = await media.createAVPlayer();
      this.player = p;
      this.playingPath = path;
      this.playPositionMs = 0;
      this.playDurationMs = Math.max(100, Math.round(durationSec * 1000));

      p.on('stateChange', async (state: string) => {
        try {
          if (state === 'initialized') {
            await p.prepare();
          } else if (state === 'prepared') {
            this.isPlaying = true;
            await p.play();
          } else if (state === 'completed' || state === 'stopped' || state === 'released') {
            this.isPlaying = false;
            this.playingPath = '';
            this.playPositionMs = 0;
          }
        } catch (e) {
          this.status = '播放失败：' + String(e);
          this.isPlaying = false;
          this.playingPath = '';
        }
      });
      p.on('timeUpdate', (timeMs: number) => {
        if (this.playingPath === path) {
          this.playPositionMs = timeMs;
        }
      });
      p.on('durationUpdate', (durMs: number) => {
        if (this.playingPath === path && durMs > 0) {
          this.playDurationMs = durMs;
        }
      });
      p.on('error', () => {
        this.status = '播放失败，请重试';
        this.isPlaying = false;
        this.playingPath = '';
      });

      this.playingFile = fs.openSync(path, fs.OpenMode.READ_ONLY);
      p.fdSrc = { fd: this.playingFile.fd, offset: 0, length: fs.statSync(path).size };
    } catch (e) {
      this.status = '播放失败：' + String(e);
      this.isPlaying = false;
      this.playingPath = '';
    }
  }

  private async generateRhythmB(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.status = '正在原生合成 10 秒节奏素材 B…';
    try {
      await this.stop();
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const path = ctx.filesDir + '/rhythm-b.wav';
      const stat = await engine.generateRhythm(path, 10.0);
      this.secondPath = path;
      this.secondLabel = '现场合成双声道节奏 (10s)';
      this.statB = stat;
      this.invalidate();
      this.status = `节奏素材 B 已生成 · ${stat.durationSec.toFixed(1)} 秒 · 48kHz / 2ch`;
      this.appendLog(`C++ 合成节奏素材 B 完成（${this.formatBytes(stat.bytes)}，RMS ${stat.rmsDb.toFixed(1)} dBFS）`);
    } catch (e) {
      this.status = '生成素材 B 失败：' + String(e);
      this.appendLog('生成素材 B 失败：' + String(e));
    } finally {
      this.busy = false;
    }
  }

  private async importAudio(isSecond: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      const uris = await new picker.DocumentViewPicker(ctx).select(options);
      if (!uris.length) {
        return;
      }
      const f = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
      const path = ctx.filesDir + (isSecond ? '/import-b.wav' : '/import-a.wav');
      try {
        if (fs.statSync(f.fd).size > 24 * 1024 * 1024) {
          throw new Error('输入文件超过 24 MB');
        }
        fs.copyFileSync(f.fd, path);
      } finally {
        fs.closeSync(f);
      }
      await this.stop();
      const stat = await engine.analyzeAudio(path, 72);
      if (isSecond) {
        this.secondPath = path;
        this.secondLabel = '已导入自定义素材 B';
        this.statB = stat;
      } else {
        this.inputPath = path;
        this.originalWavPath = path;
        this.inputLabel = '已导入自定义素材 A';
        this.statA = stat;
      }
      this.invalidate();
      this.status = `已导入素材 ${isSecond ? 'B' : 'A'} · ${stat.durationSec.toFixed(1)} 秒`;
      this.appendLog(`导入素材 ${isSecond ? 'B' : 'A'}（${stat.durationSec.toFixed(2)}s，RMS ${stat.rmsDb.toFixed(1)} dBFS）`);
    } catch (e) {
      this.status = '导入失败：' + String(e);
      this.appendLog('导入失败：' + String(e));
    } finally {
      this.busy = false;
    }
  }

  private async renderAudio(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.outputs = [];
    this.status = '正在运行华为 AudioSuite 原生管线…';
    this.appendLog(`启动原生任务：${this.getMeta().name}（mode=${this.mode}）`);
    try {
      await this.stop();
      this.cleanupLastOutputs();
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const prefix = ctx.filesDir + '/task-' + Date.now().toString();
      const report = await engine.run(
        this.inputPath,
        this.secondPath,
        prefix,
        this.mode,
        this.preset,
        this.gainA,
        this.gainB,
        this.soundFieldType,
        this.cascadeEq
      );
      this.lastCreatedPaths = report.paths.slice();
      const items: OutputCardItem[] = [];
      for (let i = 0; i < report.paths.length; i++) {
        const st: AudioStats = i < report.stats.length ? report.stats[i] : {
          durationSec: 0,
          rmsDb: -96,
          peak: 0,
          clipped: 0,
          bytes: 0,
          waveform: []
        };
        items.push({
          path: report.paths[i],
          label: report.labels[i],
          stat: st
        });
      }
      this.outputs = items;
      this.status = `原生计算完成 · 耗时 ${report.elapsedMs.toFixed(0)} ms · ${items.length} 个输出`;
      this.appendLog(`完成！耗时 ${report.elapsedMs.toFixed(0)} ms，生成 ${items.length} 个 WAV 输出`);
    } catch (e) {
      this.status = '处理失败：' + String(e);
      this.appendLog('失败：' + String(e));
    } finally {
      this.busy = false;
    }
  }

  private async saveOutput(path: string, label: string): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = [label + '.wav'];
      const uris = await new picker.DocumentViewPicker(ctx).save(options);
      if (!uris.length) {
        return;
      }
      const file = fs.openSync(uris[0], fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.copyFileSync(path, file.fd);
      } finally {
        fs.closeSync(file);
      }
      this.status = `${label}.wav 已导出`;
      this.appendLog(`已导出文件：${label}.wav`);
    } catch (e) {
      this.status = '导出未完成：' + String(e);
    }
  }

  private getPlayProgress(path: string): number {
    if (this.playingPath !== path || this.playDurationMs <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, this.playPositionMs / this.playDurationMs));
  }

  private canRun(): boolean {
    if (this.busy || this.inputPath.length === 0) {
      return false;
    }
    if ((this.mode === 2 || this.mode === 3) && this.secondPath.length === 0) {
      return false;
    }
    return true;
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        // 1. 任务简介 + 节点支持状态胶囊
        Column({ space: 8 }) {
          Row() {
            Text(this.getMeta().kicker)
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor('#8064A2')
              .letterSpacing(1.5)
            Blank()
            Row({ space: 5 }) {
              Circle({ width: 7, height: 7 })
                .fill(this.isCurrentModeSupported() ? '#0E8F86' : '#C97316')
              Text(this.isCurrentModeSupported() ? '设备支持当前节点' : '当前环境不支持此节点')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isCurrentModeSupported() ? '#0E8F86' : '#B45309')
            }
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(12)
            .backgroundColor(this.isCurrentModeSupported() ? '#E7F6F4' : '#FEF3E2')
          }
          .width('100%')

          Text(this.getMeta().title)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor('#203A59')

          Text(this.getMeta().desc)
            .fontSize(13)
            .lineHeight(20)
            .fontColor('#65788D')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 2, right: 2, top: 4 })

        // 2. 华为官网管线示意图卡片（可展开/收起）
        Column({ space: 10 }) {
          Row() {
            Column({ space: 2 }) {
              Text('PIPELINE ARCHITECTURE')
                .fontSize(10)
                .fontWeight(FontWeight.Bold)
                .fontColor('#8064A2')
                .letterSpacing(1.2)
              Text(this.getMeta().diagramCaption)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor('#203A59')
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            Text(this.showDiagram ? '收起 ▲' : '展开 ▼')
              .fontSize(12)
              .fontColor('#2F5597')
              .fontWeight(FontWeight.Medium)
          }
          .width('100%')
          .onClick(() => {
            this.showDiagram = !this.showDiagram;
          })

          if (this.showDiagram) {
            Image(this.getMeta().diagram)
              .width('100%')
              .objectFit(ImageFit.Contain)
              .borderRadius(8)
              .backgroundColor('#FAFBFD')
              .padding(6)

            Column({ space: 6 }) {
              Row({ space: 8 }) {
                Text('01').fontSize(11).fontWeight(FontWeight.Bold).fontColor('#8064A2')
                Text('输入：48kHz / 双声道 / PCM16 回调供数').fontSize(12).fontColor('#52657B').layoutWeight(1)
              }.width('100%')
              Row({ space: 8 }) {
                Text('02').fontSize(11).fontWeight(FontWeight.Bold).fontColor('#8064A2')
                Text('效果：' + this.getMeta().effectText).fontSize(12).fontColor('#52657B').layoutWeight(1)
              }.width('100%')
              Row({ space: 8 }) {
                Text('03').fontSize(11).fontWeight(FontWeight.Bold).fontColor('#8064A2')
                Text('输出：' + this.getMeta().outputText).fontSize(12).fontColor('#52657B').layoutWeight(1)
              }.width('100%')
            }
            .padding({ top: 6 })
            .border({ width: { top: 1 }, color: '#E9EDF3' })
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor('#FFFFFF')
        .borderRadius(14)
        .border({ width: 1, color: '#DCE4EF' })
        .shadow({ radius: 12, color: '#101F3A5F', offsetY: 3 })

        // 紫边提示条（对齐网页版 notice）
        Row() {
          Text(this.getMeta().notice)
            .fontSize(12)
            .lineHeight(19)
            .fontColor('#5A5370')
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 11, bottom: 11 })
        .backgroundColor('#EEEDF6')
        .borderRadius(8)
        .border({ width: { left: 3.5 }, color: '#8064A2' })

        // 3. 卡片一：01 输入素材（含真实波形 + 一键生成节奏 B）
        Column({ space: 12 }) {
          Row() {
            Column({ space: 2 }) {
              Text('01 / AUDIO INPUT')
                .fontSize(10)
                .fontWeight(FontWeight.Bold)
                .fontColor('#8064A2')
                .letterSpacing(1.5)
              Text('输入素材')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor('#203A59')
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            Text('48kHz · 2ch · PCM16')
              .fontSize(11)
              .fontColor('#65788D')
              .backgroundColor('#F0F4F9')
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(6)
          }
          .width('100%')

          // 素材 A 区域
          Column({ space: 8 }) {
            Row() {
              Text('素材 A · ' + this.inputLabel)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#203A59')
                .layoutWeight(1)
              if (this.statA) {
                Text(`${this.statA.durationSec.toFixed(1)}s · ${this.statA.rmsDb.toFixed(1)} dBFS`)
                  .fontSize(11)
                  .fontColor('#65788D')
              }
            }
            .width('100%')

            WaveformChart({
              peaks: this.statA ? this.statA.waveform : [],
              barColor: '#147AF0',
              progress: this.getPlayProgress(this.originalWavPath),
              chartHeight: 56
            })

            Row({ space: 10 }) {
              Button(this.playingPath === this.originalWavPath && this.isPlaying ? '■ 停止试听' : '▶ 试听原始 A')
                .height(36)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.playingPath === this.originalWavPath && this.isPlaying ? '#FFFFFF' : '#203A59')
                .backgroundColor(this.playingPath === this.originalWavPath && this.isPlaying ? '#8064A2' : '#EAF1F8')
                .borderRadius(8)
                .layoutWeight(1)
                .enabled(!this.busy && this.originalWavPath.length > 0)
                .onClick(() => {
                  this.togglePlay(this.originalWavPath, this.statA ? this.statA.durationSec : 1);
                })

              Button('导入自定义 A')
                .height(36)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor('#2F5597')
                .backgroundColor('#FFFFFF')
                .border({ width: 1, color: '#C6D4E4' })
                .borderRadius(8)
                .layoutWeight(1)
                .enabled(!this.busy)
                .onClick(() => {
                  this.importAudio(false);
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FAFBFD')
          .borderRadius(10)
          .border({ width: 1, color: '#E6EDF5' })

          // 素材 B 区域（混音 / 级联模式显示）
          if (this.mode === 2 || this.mode === 3) {
            Column({ space: 8 }) {
              Row() {
                Text('素材 B · ' + this.secondLabel)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#203A59')
                  .layoutWeight(1)
                if (this.statB) {
                  Text(`${this.statB.durationSec.toFixed(1)}s · ${this.statB.rmsDb.toFixed(1)} dBFS`)
                    .fontSize(11)
                    .fontColor('#65788D')
                }
              }
              .width('100%')

              if (this.statB) {
                WaveformChart({
                  peaks: this.statB.waveform,
                  barColor: '#2F5597',
                  progress: this.getPlayProgress(this.secondPath),
                  chartHeight: 48
                })
              }

              Row({ space: 8 }) {
                Button('✦ 一键生成节奏 B')
                  .height(36)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#077970')
                  .backgroundColor('#E7F6F4')
                  .border({ width: 1, color: '#B7E2DC' })
                  .borderRadius(8)
                  .layoutWeight(1.2)
                  .enabled(!this.busy)
                  .onClick(() => {
                    this.generateRhythmB();
                  })

                if (this.secondPath.length > 0) {
                  Button(this.playingPath === this.secondPath && this.isPlaying ? '■ 停止' : '▶ 试听 B')
                    .height(36)
                    .fontSize(12)
                    .fontColor('#203A59')
                    .backgroundColor('#EAF1F8')
                    .borderRadius(8)
                    .layoutWeight(0.8)
                    .enabled(!this.busy)
                    .onClick(() => {
                      this.togglePlay(this.secondPath, this.statB ? this.statB.durationSec : 10);
                    })
                }

                Button('导入 B')
                  .height(36)
                  .fontSize(12)
                  .fontColor('#2F5597')
                  .backgroundColor('#FFFFFF')
                  .border({ width: 1, color: '#C6D4E4' })
                  .borderRadius(8)
                  .layoutWeight(0.8)
                  .enabled(!this.busy)
                  .onClick(() => {
                    this.importAudio(true);
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(12)
            .backgroundColor('#FAFBFD')
            .borderRadius(10)
            .border({ width: 1, color: '#E6EDF5' })
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor('#FFFFFF')
        .borderRadius(14)
        .border({ width: 1, color: '#DCE4EF' })
        .shadow({ radius: 12, color: '#101F3A5F', offsetY: 3 })

        // 4. 卡片二：02 参数控制与可视化
        Column({ space: 14 }) {
          Column({ space: 2 }) {
            Text('02 / PARAMETERS & PIPELINE')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor('#8064A2')
              .letterSpacing(1.5)
            Text('算法参数与执行')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor('#203A59')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // 级联模式 EQ 开关
          if (this.mode === 3) {
            Row() {
              Column({ space: 2 }) {
                Text('声场前加入 10 段 EQ')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#203A59')
                Text('关闭后即严格对应华为官网“声场 → 混音”原图')
                  .fontSize(11)
                  .fontColor('#65788D')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.cascadeEq })
                .selectedColor('#8064A2')
                .enabled(!this.busy)
                .onChange((isOn: boolean) => {
                  this.cascadeEq = isOn;
                  this.invalidate();
                })
            }
            .width('100%')
            .padding(12)
            .backgroundColor('#F8FAFD')
            .borderRadius(10)
            .border({ width: 1, color: '#E6EDF5' })
          }

          // EQ 预设卡片 + 10 段频响曲线
          if (this.mode === 0 || this.mode === 4 || (this.mode === 3 && this.cascadeEq)) {
            Column({ space: 10 }) {
              Text('均衡器预设')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#203A59')
                .width('100%')

              Row({ space: 8 }) {
                ForEach(EQ_PRESET_OPTIONS, (opt: PresetOption) => {
                  Column({ space: 4 }) {
                    Text(opt.icon)
                      .fontSize(18)
                      .fontColor('#8064A2')
                      .fontWeight(FontWeight.Bold)
                    Text(opt.name)
                      .fontSize(13)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.preset === opt.index ? '#2F5597' : '#203A59')
                    Text(opt.desc)
                      .fontSize(10)
                      .lineHeight(14)
                      .fontColor('#65788D')
                      .maxLines(2)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .padding(10)
                  .layoutWeight(1)
                  .backgroundColor(this.preset === opt.index ? '#F1EEF7' : '#F8FAFD')
                  .borderRadius(10)
                  .border({
                    width: this.preset === opt.index ? 1.5 : 1,
                    color: this.preset === opt.index ? '#8064A2' : '#E0E7EF'
                  })
                  .onClick(() => {
                    if (!this.busy) {
                      this.preset = opt.index;
                      this.invalidate();
                    }
                  })
                }, (opt: PresetOption) => opt.index.toString())
              }
              .width('100%')

              EqCurveChart({ preset: this.preset })
            }
            .width('100%')
          }

          // 官方 4 种声场模式卡片（独立声场 / 级联 / 分离重混）
          if (this.mode === 6 || this.mode === 3 || this.mode === 4) {
            Column({ space: 8 }) {
              Text('官方声场模式（OH_SoundFieldType）')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#203A59')
                .width('100%')

              Row({ space: 8 }) {
                ForEach(SOUND_FIELD_OPTIONS.slice(0, 2), (sf: SoundFieldOption) => {
                  Column({ space: 3 }) {
                    Text(sf.name)
                      .fontSize(13)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.soundFieldType === sf.id ? '#2F5597' : '#203A59')
                    Text(sf.desc)
                      .fontSize(11)
                      .fontColor('#65788D')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .padding(11)
                  .layoutWeight(1)
                  .backgroundColor(this.soundFieldType === sf.id ? '#F1EEF7' : '#F8FAFD')
                  .borderRadius(10)
                  .border({
                    width: this.soundFieldType === sf.id ? 1.5 : 1,
                    color: this.soundFieldType === sf.id ? '#8064A2' : '#E0E7EF'
                  })
                  .onClick(() => {
                    if (!this.busy) {
                      this.soundFieldType = sf.id;
                      this.invalidate();
                    }
                  })
                }, (sf: SoundFieldOption) => sf.id.toString())
              }
              .width('100%')

              Row({ space: 8 }) {
                ForEach(SOUND_FIELD_OPTIONS.slice(2, 4), (sf: SoundFieldOption) => {
                  Column({ space: 3 }) {
                    Text(sf.name)
                      .fontSize(13)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.soundFieldType === sf.id ? '#2F5597' : '#203A59')
                    Text(sf.desc)
                      .fontSize(11)
                      .fontColor('#65788D')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .padding(11)
                  .layoutWeight(1)
                  .backgroundColor(this.soundFieldType === sf.id ? '#F1EEF7' : '#F8FAFD')
                  .borderRadius(10)
                  .border({
                    width: this.soundFieldType === sf.id ? 1.5 : 1,
                    color: this.soundFieldType === sf.id ? '#8064A2' : '#E0E7EF'
                  })
                  .onClick(() => {
                    if (!this.busy) {
                      this.soundFieldType = sf.id;
                      this.invalidate();
                    }
                  })
                }, (sf: SoundFieldOption) => sf.id.toString())
              }
              .width('100%')
            }
            .width('100%')
          }

          // 底噪抑制说明卡片
          if (this.mode === 5) {
            Column({ space: 6 }) {
              Text('EFFECT_NODE_TYPE_NOISE_REDUCTION')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor('#0E8F86')
              Text('系统原生降噪节点会在管线内自动分析背景稳态/非稳态底噪并抑制，无需手动调参。点击下方按钮直接输出降噪 WAV 并与原音对比。')
                .fontSize(12)
                .lineHeight(19)
                .fontColor('#52657B')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(12)
            .backgroundColor('#F4FAF9')
            .borderRadius(10)
            .border({ width: 1, color: '#CBE9E4' })
          }

          // 音源分离结构预览
          if (this.mode === 1) {
            Column({ space: 8 }) {
              Text('输入 A (Stereo PCM16)')
                .fontSize(12)
                .fontColor('#52657B')
              Text('↓  EFFECT_MULTII_OUTPUT_NODE_TYPE_AUDIO_SEPARATION  ↓')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor('#8064A2')
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .backgroundColor('#EEEBF6')
                .borderRadius(8)
              Row({ space: 16 }) {
                Text('通道 0：分离人声').fontSize(12).fontColor('#203A59')
                Text('通道 1：分离背景声').fontSize(12).fontColor('#203A59')
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor('#F7F8FC')
            .borderRadius(10)
            .border({ width: 1, color: '#E6EBF4' })
          }

          // 两路增益滑块（混音 / 级联 / 分离重混）
          if (this.mode === 2 || this.mode === 3 || this.mode === 4) {
            Column({ space: 6 }) {
              Row() {
                Text(this.mode === 4 ? '分离人声增益' : '素材 A 增益')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#203A59')
                Blank()
                Text(this.gainA.toFixed(2))
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#0E8F86')
              }
              .width('100%')

              Slider({ value: this.gainA, min: 0, max: 1, step: 0.05 })
                .selectedColor('#0E8F86')
                .blockColor('#0E8F86')
                .enabled(!this.busy)
                .onChange((val: number) => {
                  this.gainA = val;
                  this.invalidate();
                })

              Row() {
                Text(this.mode === 4 ? '分离背景声增益' : '素材 B 增益')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#203A59')
                Blank()
                Text(this.gainB.toFixed(2))
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#0E8F86')
              }
              .width('100%')

              Slider({ value: this.gainB, min: 0, max: 1, step: 0.05 })
                .selectedColor('#0E8F86')
                .blockColor('#0E8F86')
                .enabled(!this.busy)
                .onChange((val: number) => {
                  this.gainB = val;
                  this.invalidate();
                })

              Text('建议两路增益之和 ≤ 1.0，为混音与 EQ 保留动态余量，避免削波。')
                .fontSize(11)
                .fontColor('#7D8BA0')
            }
            .width('100%')
          }

          // 当前管线链路预览条
          Row() {
            Text(this.getChainText())
              .fontSize(12)
              .lineHeight(18)
              .fontColor('#4A6581')
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#F8FAFD')
          .borderRadius(8)
          .border({ width: 1, color: '#E6EBF2' })

          // 深蓝主执行按钮
          Button() {
            Row({ space: 8 }) {
              if (this.busy) {
                LoadingProgress()
                  .width(18)
                  .height(18)
                  .color('#FFFFFF')
              }
              Text(this.busy ? '正在运行原生 AudioSuite 算法…' : '运行原生 AudioSuite 算法')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
            }
            .justifyContent(FlexAlign.Center)
          }
          .width('100%')
          .height(48)
          .backgroundColor(this.canRun() ? '#2F5597' : '#9EB1CC')
          .borderRadius(10)
          .enabled(this.canRun())
          .onClick(() => {
            this.renderAudio();
          })

          // 状态文本
          Text(this.status)
            .fontSize(12)
            .fontColor(this.status.startsWith('处理失败') || this.status.startsWith('初始化失败') ? '#B45309' : '#0E8F86')
            .width('100%')
        }
        .width('100%')
        .padding(16)
        .backgroundColor('#FFFFFF')
        .borderRadius(14)
        .border({ width: 1, color: '#DCE4EF' })
        .shadow({ radius: 12, color: '#101F3A5F', offsetY: 3 })

        // 5. 卡片三：03 输出结果试听与导出
        Column({ space: 12 }) {
          Row() {
            Column({ space: 2 }) {
              Text('03 / OUTPUTS')
                .fontSize(10)
                .fontWeight(FontWeight.Bold)
                .fontColor('#8064A2')
                .letterSpacing(1.5)
              Text('输出结果与对比试听')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor('#203A59')
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            if (this.outputs.length > 0) {
              Text(`${this.outputs.length} 路 WAV`)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#0E8F86')
                .backgroundColor('#E7F6F4')
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(6)
            }
          }
          .width('100%')

          if (this.outputs.length === 0) {
            Text('点击上方“运行原生 AudioSuite 算法”后，此处将展示真实波形、RMS/峰值指标与试听导出卡片。')
              .fontSize(12)
              .lineHeight(20)
              .fontColor('#8C9AAD')
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ top: 18, bottom: 18 })
          } else {
            ForEach(this.outputs, (item: OutputCardItem) => {
              Column({ space: 10 }) {
                Row() {
                  Text(item.label)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#2F5597')
                    .layoutWeight(1)
                  Text(this.formatBytes(item.stat.bytes))
                    .fontSize(11)
                    .fontColor('#65788D')
                }
                .width('100%')

                WaveformChart({
                  peaks: item.stat.waveform,
                  barColor: '#0E8F86',
                  progress: this.getPlayProgress(item.path),
                  chartHeight: 54
                })

                // 量化指标行
                Text(
                  `${item.stat.durationSec.toFixed(2)}s · 峰值 ${item.stat.peak.toFixed(3)} · ` +
                  `RMS ${item.stat.rmsDb.toFixed(1)} dBFS`
                )
                  .fontSize(11)
                  .fontColor('#65788D')
                  .width('100%')

                if (item.stat.clipped > 0) {
                  Text(`检测到 ${item.stat.clipped} 个满幅削波采样，建议适当降低增益后重新运行。`)
                    .fontSize(11)
                    .fontColor('#A44A15')
                    .width('100%')
                }

                // 播放进度条（正在播放当前输出时显示实时进度）
                if (this.playingPath === item.path) {
                  Row({ space: 8 }) {
                    Text(this.formatTime(this.playPositionMs))
                      .fontSize(10)
                      .fontColor('#65788D')
                    Progress({
                      value: this.playPositionMs,
                      total: Math.max(100, this.playDurationMs),
                      type: ProgressType.Linear
                    })
                      .color('#8064A2')
                      .backgroundColor('#E2EAF2')
                      .layoutWeight(1)
                    Text(this.formatTime(this.playDurationMs))
                      .fontSize(10)
                      .fontColor('#65788D')
                  }
                  .width('100%')
                }

                Row({ space: 10 }) {
                  Button(this.playingPath === item.path && this.isPlaying ? '■ 停止播放' : '▶ 试听结果')
                    .height(36)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .backgroundColor(this.playingPath === item.path && this.isPlaying ? '#8064A2' : '#0E8F86')
                    .borderRadius(8)
                    .layoutWeight(1)
                    .enabled(!this.busy)
                    .onClick(() => {
                      this.togglePlay(item.path, item.stat.durationSec);
                    })

                  Button('导出 WAV ↓')
                    .height(36)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#2F5597')
                    .backgroundColor('#FFFFFF')
                    .border({ width: 1, color: '#C6D4E4' })
                    .borderRadius(8)
                    .layoutWeight(1)
                    .enabled(!this.busy)
                    .onClick(() => {
                      this.saveOutput(item.path, item.label);
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(14)
              .backgroundColor('#FAFBFD')
              .borderRadius(10)
              .border({ width: 1, color: '#E1E9F0' })
            }, (item: OutputCardItem) => item.path)
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor('#FFFFFF')
        .borderRadius(14)
        .border({ width: 1, color: '#DCE4EF' })
        .shadow({ radius: 12, color: '#101F3A5F', offsetY: 3 })

        // 6. 可折叠运行日志终端卡
        Column({ space: 8 }) {
          Row() {
            Text('运行日志（OHAudioSuite Native）')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#52657B')
            Blank()
            Text(this.showLog ? '收起 ▲' : '展开 ▼')
              .fontSize(12)
              .fontColor('#2F5597')
          }
          .width('100%')
          .onClick(() => {
            this.showLog = !this.showLog;
          })

          if (this.showLog) {
            Text(this.logs.length > 0 ? this.logs.join('\n') : '暂无运行记录。')
              .fontSize(11)
              .lineHeight(18)
              .fontColor('#BCD3E9')
              .width('100%')
              .padding(12)
              .backgroundColor('#203956')
              .borderRadius(8)
          }
        }
        .width('100%')
        .padding(14)
        .backgroundColor('#FFFFFF')
        .borderRadius(12)
        .border({ width: 1, color: '#DCE4EF' })
      }
      .padding({ left: 16, right: 16, top: 14, bottom: 28 })
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F5F7FB')
    .scrollBar(BarState.Off)
  }
}
