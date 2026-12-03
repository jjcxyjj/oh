// SPDX-License-Identifier: Apache-2.0
// 离线音频编辑实验室主入口：复刻网页版深蓝/紫罗兰浅色实验风格，7 任务单页无缝切换。
import { OfflineTask } from '../components/OfflineTask';

interface TabItem {
  mode: number;
  num: string;
  label: string;
}

const LAB_TABS: TabItem[] = [
  { mode: 0, num: '01', label: '均衡器' },
  { mode: 1, num: '02', label: '音源分离' },
  { mode: 2, num: '03', label: '双素材混音' },
  { mode: 3, num: '04', label: '节点级联' },
  { mode: 4, num: '05', label: '分离重混' },
  { mode: 5, num: '06', label: '底噪抑制' },
  { mode: 6, num: '07', label: '声场调节' }
];

@Entry
@Component
struct Index {
  @State currentMode: number = 0;

  build() {
    Column() {
      // 顶部品牌栏（#2F5597 深蓝 + 3vp #8064A2 紫罗兰强调线）
      Row() {
        Column({ space: 2 }) {
          Text('AUDIO SUITE · LAB')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .letterSpacing(1.6)
          Text('华为官方 OHAudioSuite 端侧离线编创实验室')
            .fontSize(11)
            .fontColor('#C6D7EC')
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Row({ space: 5 }) {
          Circle({ width: 7, height: 7 })
            .fill('#4CE0C6')
          Text('Native C++')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#E4EFFC')
        }
        .padding({ left: 9, right: 9, top: 4, bottom: 4 })
        .backgroundColor('#23FFFFFF')
        .borderRadius(12)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .backgroundColor('#2F5597')
      .border({ width: { bottom: 3 }, color: '#8064A2' })

      // 7 任务横向滑动 Tab 导航栏
      Scroll() {
        Row({ space: 4 }) {
          ForEach(LAB_TABS, (tab: TabItem) => {
            Column({ space: 6 }) {
              Row({ space: 4 }) {
                Text(tab.num)
                  .fontSize(10)
                  .fontColor(this.currentMode === tab.mode ? '#8064A2' : '#94A3B8')
                  .fontWeight(FontWeight.Bold)
                Text(tab.label)
                  .fontSize(13)
                  .fontWeight(this.currentMode === tab.mode ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.currentMode === tab.mode ? '#2F5597' : '#65758C')
              }
              .padding({ left: 12, right: 12, top: 11, bottom: 4 })

              Row()
                .width('78%')
                .height(3)
                .borderRadius(2)
                .backgroundColor(this.currentMode === tab.mode ? '#8064A2' : Color.Transparent)
            }
            .backgroundColor(this.currentMode === tab.mode ? '#EDF1F9' : Color.Transparent)
            .borderRadius({ topLeft: 8, topRight: 8 })
            .onClick(() => {
              this.currentMode = tab.mode;
            })
          }, (tab: TabItem) => tab.mode.toString())
        }
        .padding({ left: 10, right: 10 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .backgroundColor('#FFFFFF')
      .border({ width: { bottom: 1 }, color: '#D9E1EB' })

      // 实验室主工作区
      OfflineTask({ mode: this.currentMode }).layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F5F7FB')
  }
}
