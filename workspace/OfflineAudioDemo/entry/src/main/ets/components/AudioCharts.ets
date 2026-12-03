// SPDX-License-Identifier: Apache-2.0
// 仿网页版 Canvas 可视化组件：10 段 EQ 增益曲线图 & 音频真实波形图。

const EQ_PRESETS: number[][] = [
  [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [-8, -6, -4, -2, 0, 2, 2, 0, -2, -4],
  [5, 4, 3, 1, 0, -1, -2, -2, -3, -4]
];
const EQ_FREQS: string[] = ['31', '62', '125', '250', '500', '1k', '2k', '4k', '8k', '16k'];

@Component
export struct EqCurveChart {
  @Prop @Watch('draw') preset: number = 1;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  private draw(): void {
    if (!this.ready) {
      return;
    }
    const w = this.ctx.width;
    const h = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);

    const safeIdx = this.preset >= 0 && this.preset < EQ_PRESETS.length ? this.preset : 0;
    const values = EQ_PRESETS[safeIdx];
    const padL = 16;
    const padR = 16;
    const padT = 22;
    const padB = 22;
    const plotW = Math.max(10, w - padL - padR);
    const plotH = Math.max(10, h - padT - padB);
    const midY = padT + plotH * 0.5;
    const scaleY = plotH / 20.0;

    // 参考网格线 (-8 / 0 / +8 dB)
    const gridDbs: number[] = [-8, 0, 8];
    for (let i = 0; i < gridDbs.length; i++) {
      const db = gridDbs[i];
      const y = midY - db * scaleY;
      this.ctx.strokeStyle = db === 0 ? '#B6C9DE' : '#E4ECF4';
      this.ctx.lineWidth = db === 0 ? 1.2 : 0.8;
      this.ctx.beginPath();
      this.ctx.moveTo(padL, y);
      this.ctx.lineTo(w - padR, y);
      this.ctx.stroke();
    }

    const xs: number[] = [];
    const ys: number[] = [];
    for (let i = 0; i < values.length; i++) {
      xs.push(padL + (plotW * i) / (values.length - 1));
      ys.push(midY - values[i] * scaleY);
    }

    // 渐变填充区域
    const grad = this.ctx.createLinearGradient(0, padT, 0, h - padB);
    grad.addColorStop(0, 'rgba(128, 100, 162, 0.25)');
    grad.addColorStop(1, 'rgba(128, 100, 162, 0.03)');
    this.ctx.fillStyle = grad;
    this.ctx.beginPath();
    this.ctx.moveTo(xs[0], h - padB);
    for (let i = 0; i < xs.length; i++) {
      this.ctx.lineTo(xs[i], ys[i]);
    }
    this.ctx.lineTo(xs[xs.length - 1], h - padB);
    this.ctx.closePath();
    this.ctx.fill();

    // 紫色曲线
    this.ctx.strokeStyle = '#8064A2';
    this.ctx.lineWidth = 2.2;
    this.ctx.beginPath();
    for (let i = 0; i < xs.length; i++) {
      if (i === 0) {
        this.ctx.moveTo(xs[i], ys[i]);
      } else {
        this.ctx.lineTo(xs[i], ys[i]);
      }
    }
    this.ctx.stroke();

    // 节点圆点 + dB 数值 + 频率标签
    this.ctx.font = '10vp sans-serif';
    this.ctx.textAlign = 'center';
    for (let i = 0; i < xs.length; i++) {
      this.ctx.fillStyle = '#FFFFFF';
      this.ctx.strokeStyle = '#8064A2';
      this.ctx.lineWidth = 1.8;
      this.ctx.beginPath();
      this.ctx.arc(xs[i], ys[i], 3.5, 0, Math.PI * 2);
      this.ctx.fill();
      this.ctx.stroke();

      const label = (values[i] > 0 ? '+' : '') + values[i].toString();
      this.ctx.fillStyle = '#2F5597';
      this.ctx.fillText(label, xs[i], ys[i] - 7);

      this.ctx.fillStyle = '#72849A';
      this.ctx.fillText(EQ_FREQS[i], xs[i], h - 6);
    }
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text('10 段频响曲线 (31Hz – 16kHz)')
          .fontSize(11)
          .fontColor('#65788D')
          .fontWeight(FontWeight.Medium)
        Blank()
        Text('单位：dB')
          .fontSize(11)
          .fontColor('#8A98AA')
      }
      .width('100%')

      Canvas(this.ctx)
        .width('100%')
        .height(132)
        .backgroundColor('#F8FAFD')
        .borderRadius(10)
        .border({ width: 1, color: '#E8EEF5' })
        .onReady(() => {
          this.ready = true;
          this.draw();
        })
    }
    .width('100%')
  }
}

@Component
export struct WaveformChart {
  @Prop @Watch('draw') peaks: number[] = [];
  @Prop @Watch('draw') barColor: string = '#147AF0';
  @Prop @Watch('draw') progress: number = 0; // 0 ~ 1
  @Prop chartHeight: number = 58;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  private draw(): void {
    if (!this.ready) {
      return;
    }
    const w = this.ctx.width;
    const h = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);

    // 中心基准线
    this.ctx.strokeStyle = '#E2EAF2';
    this.ctx.lineWidth = 1;
    this.ctx.beginPath();
    this.ctx.moveTo(8, h * 0.5);
    this.ctx.lineTo(w - 8, h * 0.5);
    this.ctx.stroke();

    const count = this.peaks.length;
    if (count === 0) {
      this.ctx.fillStyle = '#9BA9B9';
      this.ctx.font = '11vp sans-serif';
      this.ctx.textAlign = 'center';
      this.ctx.fillText('波形加载中…', w * 0.5, h * 0.5 + 4);
      return;
    }

    const padX = 8;
    const usableW = Math.max(10, w - padX * 2);
    const step = usableW / count;
    const barW = Math.max(1.5, step * 0.62);
    const maxHalf = h * 0.43;

    for (let i = 0; i < count; i++) {
      const ratio = i / count;
      const amp = Math.max(0.04, Math.min(1.0, this.peaks[i]));
      const half = amp * maxHalf;
      const x = padX + i * step;
      if (this.progress > 0 && ratio <= this.progress) {
        this.ctx.fillStyle = '#8064A2';
      } else {
        this.ctx.fillStyle = this.barColor;
      }
      this.ctx.fillRect(x, h * 0.5 - half, barW, half * 2);
    }
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(this.chartHeight)
      .backgroundColor('#F4F8FB')
      .borderRadius(8)
      .border({ width: 1, color: '#E6EEF5' })
      .onReady(() => {
        this.ready = true;
        this.draw();
      })
  }
}
