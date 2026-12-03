# oh：鸿蒙离线音频编辑实验室

华为 AudioSuite 离线音频处理的学习、演示与交付仓库。

## 目录

```text
oh/
├── ppt/          演示材料：方案 deck、演示视频、场景配乐、生成提示词
├── docs/         技术方案与代码导读
├── workspace/    核心代码
│   ├── OfflineAudioDemo/   DevEco Studio 工程（ArkTS + N-API + C++）
│   ├── Demo演示/           浏览器版交互实验室（HTML/JS，双击即可运行）
│   ├── 安装包/             未签名 HAP
│   ├── build_demo.command  重新构建原生工程
│   └── README_交付导航.md  workspace 详细说明
└── archive/      历史交付包与原始样例（仅供参考）
    ├── deepseek-demo/      早期定制 Demo 工程副本
    ├── sourcecode/         AudioSuiteSample 官方原始样例
    └── main/               早期 DevEco 工程残留
```

## 从这里开始

| 想看什么 | 打开 |
| --- | --- |
| 跑起来看看效果 | `workspace/Demo演示/index.html`（双击即可） |
| 读代码 | `docs/代码导读.md` |
| 接鸿蒙工程 | `workspace/OfflineAudioDemo/`，用 DevEco Studio 打开 |
| 讲方案 | `ppt/` 下的 deck |
| 技术细节 | `docs/AudioSuite_离线编辑技术方案.md` |

## 构建

```bash
cd workspace && ./build_demo.command
```

需要 DevEco Studio 与 HarmonyOS 6.1.1 API 24。产物为未签名 HAP，真机运行前需配置签名。

## 关于 Git LFS

`*.pptx` 和 `*.mp4` 由 Git LFS 管理。克隆前请先安装：

```bash
brew install git-lfs && git lfs install
```

否则拿到的只是指针文件。
