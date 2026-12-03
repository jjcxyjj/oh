// SPDX-License-Identifier: Apache-2.0
#pragma once
#include <cstdint>
#include <string>
#include <vector>

struct AudioStats {
    double durationSec = 0.0;
    double rmsDb = -96.0;
    double peak = 0.0;
    int clipped = 0;
    uint32_t bytes = 0;
    std::vector<double> waveform;
};

struct DeviceCapabilities {
    bool eq = false;
    bool separation = false;
    bool mixer = false;
    bool soundField = false;
    bool noiseReduction = false;
};

// 0 EQ / 1 分离 / 2 混音 / 3 级联(可选EQ→声场→混音) / 4 分离后重混 / 5 底噪抑制 / 6 独立声场
struct RenderJob {
    std::string inputA, inputB, prefix;
    int mode = 0;
    int preset = 1;
    double gainA = 0.7;
    double gainB = 0.3;
    int soundFieldType = 1; // 1 前置 / 2 宏大 / 3 聆听 / 4 宽广
    bool cascadeEq = true;

    std::vector<std::string> paths;
    std::vector<std::string> labels;
    std::vector<AudioStats> stats;
    std::string error;
    long elapsedMs = 0;
};

// 在 N-API 后台线程调用。内部运行 AudioSuite，输出全新的 WAV 文件并计算波形统计。
void RunAudioJob(RenderJob& job);

// 检测当前设备/模拟器支持的 AudioSuite 效果节点。
DeviceCapabilities QueryDeviceCapabilities();

// 解析 48kHz 双声道 PCM16 WAV 或裸 PCM，返回时长、RMS、峰值及降采样波形包络。
AudioStats AnalyzeAudioFile(const std::string& path, int bins = 72);

// 生成 48kHz 双声道 PCM16 节奏 WAV 素材（用于混音/级联演示，无需外部导入即可测试）。
AudioStats GenerateRhythmWavFile(const std::string& path, double durationSec = 10.0, int bins = 72);
