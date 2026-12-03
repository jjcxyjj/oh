// SPDX-License-Identifier: Apache-2.0
#include "audio_pipeline.h"
#include "wav_io.h"
#include <ohaudiosuite/native_audio_suite_engine.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <memory>
#include <mutex>

namespace {
constexpr double kPi = 3.14159265358979323846;

void Check(OH_AudioSuite_Result code, const char* operation) {
    Require(code == AUDIOSUITE_SUCCESS,
        std::string(operation) + " 失败，AudioSuite code=" + std::to_string(code));
}
#define AS(call) Check((call), #call)

int32_t RequestPcm(OH_AudioNode*, void* user, void* buffer, int32_t size, bool* finished) {
    return user ? static_cast<PcmReader*>(user)->Read(buffer, size, finished) : -1;
}

OH_SoundFieldType MapSoundField(int fieldType) {
    switch (fieldType) {
        case 2: return SOUND_FIELD_GRAND;
        case 3: return SOUND_FIELD_NEAR;
        case 4: return SOUND_FIELD_WIDE;
        case 1:
        default: return SOUND_FIELD_FRONT_FACING;
    }
}

bool IsSupportedSafe(OH_AudioNode_Type type) {
    bool supported = false;
    OH_AudioSuite_Result res = OH_AudioSuiteEngine_IsNodeTypeSupported(type, &supported);
    return res == AUDIOSUITE_SUCCESS && supported;
}

// 管线拥有节点，离开作用域时停止并释放。输入 reader 的寿命必须长于管线。
class Pipeline {
    OH_AudioSuiteEngine* engine_ = nullptr;
    OH_AudioNodeBuilder* builder_ = nullptr;
    std::vector<OH_AudioNode*> nodes_;
public:
    OH_AudioSuitePipeline* handle = nullptr;
    bool started = false;

    void Init() {
        AS(OH_AudioSuiteEngine_Create(&engine_));
        AS(OH_AudioSuiteEngine_CreatePipeline(engine_, &handle, AUDIOSUITE_PIPELINE_EDIT_MODE));
        AS(OH_AudioSuiteNodeBuilder_Create(&builder_));
    }

    ~Pipeline() {
        if (started) OH_AudioSuiteEngine_StopPipeline(handle);
        for (auto it = nodes_.rbegin(); it != nodes_.rend(); ++it) OH_AudioSuiteEngine_DestroyNode(*it);
        if (builder_) OH_AudioSuiteNodeBuilder_Destroy(builder_);
        if (handle) OH_AudioSuiteEngine_DestroyPipeline(handle);
        if (engine_) OH_AudioSuiteEngine_Destroy(engine_);
    }

    OH_AudioNode* Node(OH_AudioNode_Type type, PcmReader* reader = nullptr) {
        bool supported = false;
        AS(OH_AudioSuiteEngine_IsNodeTypeSupported(type, &supported));
        Require(supported, "当前设备不支持节点 " + std::to_string(type) + "（音源分离等 AI 节点需真机 NPU）");
        AS(OH_AudioSuiteNodeBuilder_Reset(builder_));
        AS(OH_AudioSuiteNodeBuilder_SetNodeType(builder_, type));
        if (type == INPUT_NODE_TYPE_DEFAULT || type == OUTPUT_NODE_TYPE_DEFAULT) {
            OH_AudioFormat f{};
            f.samplingRate = SAMPLE_RATE_48000;
            f.channelLayout = CH_LAYOUT_STEREO;
            f.channelCount = 2;
            f.sampleFormat = AUDIO_SAMPLE_S16LE;
            f.encodingType = AUDIO_ENCODING_TYPE_RAW;
            AS(OH_AudioSuiteNodeBuilder_SetFormat(builder_, f));
        }
        if (reader) AS(OH_AudioSuiteNodeBuilder_SetRequestDataCallback(builder_, RequestPcm, reader));
        OH_AudioNode* n = nullptr;
        AS(OH_AudioSuiteEngine_CreateNode(handle, builder_, &n));
        nodes_.push_back(n);
        return n;
    }

    void Connect(OH_AudioNode* a, OH_AudioNode* b) { AS(OH_AudioSuiteEngine_ConnectNodes(a, b)); }

    OH_AudioNode* Equalizer(OH_AudioNode* source, int preset) {
        auto eq = Node(EFFECT_NODE_TYPE_EQUALIZER);
        const int gains[3][10] = {
            {0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
            {-8, -6, -4, -2, 0, 2, 2, 0, -2, -4},
            {5, 4, 3, 1, 0, -1, -2, -2, -3, -4}
        };
        OH_EqualizerFrequencyBandGains g{};
        std::copy(gains[preset], gains[preset] + 10, g.gains);
        AS(OH_AudioSuiteEngine_SetEqualizerFrequencyBandGains(eq, g));
        Connect(source, eq);
        return eq;
    }

    OH_AudioNode* SoundField(OH_AudioNode* source, int fieldType) {
        auto field = Node(EFFECT_NODE_TYPE_SOUND_FIELD);
        AS(OH_AudioSuiteEngine_SetSoundFieldType(field, MapSoundField(fieldType)));
        Connect(source, field);
        return field;
    }

    OH_AudioNode* NoiseReduction(OH_AudioNode* source) {
        auto nr = Node(EFFECT_NODE_TYPE_NOISE_REDUCTION);
        Connect(source, nr);
        return nr;
    }

    // 分离节点必须使用 MultiRenderFrame，两块缓存分别接收人声、背景声。
    void Render(WavWriter& first, WavWriter* second = nullptr) {
        AS(OH_AudioSuiteEngine_StartPipeline(handle));
        started = true;
        std::array<unsigned char, 3840> a{}, b{};
        void* buffers[] = {a.data(), b.data()};
        OH_AudioDataArray multi{buffers, 2, 3840};
        bool finished = false;
        int frames = 0;
        while (!finished) {
            Require(++frames <= 10000, "渲染超过帧数上限");
            int32_t count = 0;
            if (second) {
                AS(OH_AudioSuiteEngine_MultiRenderFrame(handle, &multi, &count, &finished));
            } else {
                AS(OH_AudioSuiteEngine_RenderFrame(handle, a.data(), a.size(), &count, &finished));
            }
            Require(count >= 0 && count <= 3840 && count % 4 == 0 && (count > 0 || finished),
                "无效渲染帧或渲染无进展");
            first.Append(a.data(), count);
            if (second) second->Append(b.data(), count);
        }
        AS(OH_AudioSuiteEngine_StopPipeline(handle));
        started = false;
        first.Commit();
        if (second) second->Commit();
    }
};

void Separate(const std::string& input, const std::string& vocal, const std::string& background) {
    PcmReader a(input);
    WavWriter v(vocal), b(background);
    Pipeline p;
    p.Init();
    auto source = p.Node(INPUT_NODE_TYPE_DEFAULT, &a);
    auto separation = p.Node(EFFECT_MULTII_OUTPUT_NODE_TYPE_AUDIO_SEPARATION);
    auto output = p.Node(OUTPUT_NODE_TYPE_DEFAULT);
    p.Connect(source, separation);
    p.Connect(separation, output);
    p.Render(v, &b);
}

void RunSingleEffect(const std::string& input, const std::string& output, int mode, int preset, int fieldType) {
    PcmReader a(input, 1.0);
    WavWriter writer(output);
    Pipeline p;
    p.Init();
    auto tail = p.Node(INPUT_NODE_TYPE_DEFAULT, &a);
    if (mode == 0) {
        tail = p.Equalizer(tail, preset);
    } else if (mode == 5) {
        tail = p.NoiseReduction(tail);
    } else if (mode == 6) {
        tail = p.SoundField(tail, fieldType);
    }
    auto outputNode = p.Node(OUTPUT_NODE_TYPE_DEFAULT);
    p.Connect(tail, outputNode);
    p.Render(writer);
}

void RunMixGraph(const RenderJob& job, const std::string& aPath, const std::string& bPath,
                 const std::string& output, bool useEq, bool useField) {
    PcmReader a(aPath, job.gainA);
    PcmReader b(bPath, job.gainB);
    WavWriter writer(output);
    Pipeline p;
    p.Init();
    auto tail = p.Node(INPUT_NODE_TYPE_DEFAULT, &a);
    if (useEq) tail = p.Equalizer(tail, job.preset);
    if (useField) tail = p.SoundField(tail, job.soundFieldType);
    auto sourceB = p.Node(INPUT_NODE_TYPE_DEFAULT, &b);
    auto mixer = p.Node(EFFECT_NODE_TYPE_AUDIO_MIXER);
    p.Connect(tail, mixer);
    p.Connect(sourceB, mixer);
    auto outputNode = p.Node(OUTPUT_NODE_TYPE_DEFAULT);
    p.Connect(mixer, outputNode);
    p.Render(writer);
}
} // namespace

DeviceCapabilities QueryDeviceCapabilities() {
    DeviceCapabilities cap;
    cap.eq = IsSupportedSafe(EFFECT_NODE_TYPE_EQUALIZER);
    cap.separation = IsSupportedSafe(EFFECT_MULTII_OUTPUT_NODE_TYPE_AUDIO_SEPARATION);
    cap.mixer = IsSupportedSafe(EFFECT_NODE_TYPE_AUDIO_MIXER);
    cap.soundField = IsSupportedSafe(EFFECT_NODE_TYPE_SOUND_FIELD);
    cap.noiseReduction = IsSupportedSafe(EFFECT_NODE_TYPE_NOISE_REDUCTION);
    return cap;
}

AudioStats AnalyzeAudioFile(const std::string& path, int bins) {
    AudioStats st;
    if (bins < 8) bins = 8;
    if (bins > 200) bins = 200;
    st.waveform.assign(static_cast<size_t>(bins), 0.0);

    FILE* f = fopen(path.c_str(), "rb");
    Require(f != nullptr, "无法读取音频统计: " + path);
    std::unique_ptr<FILE, decltype(&fclose)> guard(f, &fclose);

    Require(fseek(f, 0, SEEK_END) == 0, "统计定位失败");
    long total = ftell(f);
    rewind(f);
    Require(total > 0, "音频文件为空");
    st.bytes = static_cast<uint32_t>(total);

    long dataStart = 0;
    long dataSize = total;
    unsigned char h[12]{};
    if (fread(h, 1, 12, f) == 12 && !memcmp(h, "RIFF", 4) && !memcmp(h + 8, "WAVE", 4)) {
        while (ftell(f) + 8 <= total) {
            unsigned char chunk[8]{};
            if (fread(chunk, 1, 8, f) != 8) break;
            uint32_t sz = Get32(chunk + 4);
            long start = ftell(f);
            if (!memcmp(chunk, "data", 4)) {
                dataStart = start;
                dataSize = static_cast<long>(std::min<uint64_t>(sz, static_cast<uint64_t>(total - start)));
                break;
            }
            if (fseek(f, start + sz + (sz & 1), SEEK_SET) != 0) break;
        }
    }

    Require(dataSize >= 4, "音频有效数据为空");
    Require(fseek(f, dataStart, SEEK_SET) == 0, "PCM 统计定位失败");

    long totalFrames = dataSize / 4;
    st.durationSec = static_cast<double>(totalFrames) / 48000.0;

    double energy = 0.0;
    double peak = 0.0;
    int clipped = 0;
    long frameIdx = 0;
    std::array<unsigned char, 16384> buf{};
    long remaining = dataSize;

    while (remaining > 0) {
        size_t toRead = static_cast<size_t>(std::min<long>(remaining, static_cast<long>(buf.size())));
        toRead -= (toRead % 4);
        if (toRead == 0) break;
        size_t got = fread(buf.data(), 1, toRead, f);
        if (got < 4) break;
        got -= (got % 4);
        remaining -= static_cast<long>(got);

        for (size_t i = 0; i < got; i += 4) {
            int16_t l = static_cast<int16_t>(Get16(buf.data() + i));
            int16_t r = static_cast<int16_t>(Get16(buf.data() + i + 2));
            double fl = static_cast<double>(l) / 32768.0;
            double fr = static_cast<double>(r) / 32768.0;
            double m = std::max(std::abs(fl), std::abs(fr));
            energy += fl * fl + fr * fr;
            if (m > peak) peak = m;
            if (l == 32767 || l == -32768 || r == 32767 || r == -32768) clipped++;

            size_t bin = static_cast<size_t>((frameIdx * bins) / std::max<long>(1, totalFrames));
            if (bin >= static_cast<size_t>(bins)) bin = static_cast<size_t>(bins - 1);
            if (m > st.waveform[bin]) st.waveform[bin] = m;
            frameIdx++;
        }
    }

    double rms = std::sqrt(energy / std::max<double>(1.0, static_cast<double>(frameIdx) * 2.0));
    st.rmsDb = rms > 1e-9 ? (20.0 * std::log10(rms)) : -96.0;
    st.peak = peak;
    st.clipped = clipped;
    return st;
}

AudioStats GenerateRhythmWavFile(const std::string& path, double durationSec, int bins) {
    if (durationSec < 1.0) durationSec = 1.0;
    if (durationSec > 30.0) durationSec = 30.0;
    const long totalFrames = static_cast<long>(std::lround(durationSec * 48000.0));
    WavWriter writer(path);
    std::array<unsigned char, 4096> chunk{};
    uint32_t seed = 12345u;
    long idx = 0;

    while (idx < totalFrames) {
        size_t pos = 0;
        while (pos + 4 <= chunk.size() && idx < totalFrames) {
            double t = static_cast<double>(idx) / 48000.0;
            double beat = std::fmod(t, 0.5);
            double kick = 0.28 * std::sin(2.0 * kPi * (55.0 * beat + 9.0 * (1.0 - std::exp(-beat * 35.0)))) *
                          std::exp(-beat * 22.0);
            seed = seed * 1664525u + 1013904223u;
            double hat = (static_cast<double>(seed) / 4294967296.0 * 2.0 - 1.0) * 0.065 *
                         std::exp(-std::fmod(t, 0.25) * 95.0);
            double bassFreq = (static_cast<int>(t / 2.0) % 2) ? 110.0 : 82.4069;
            double bass = 0.07 * std::sin(2.0 * kPi * bassFreq * t);
            double l = std::clamp(kick + bass + hat, -1.0, 1.0);
            double r = std::clamp(kick + bass - hat, -1.0, 1.0);
            int16_t sl = static_cast<int16_t>(std::lround(l * (l < 0 ? 32768.0 : 32767.0)));
            int16_t sr = static_cast<int16_t>(std::lround(r * (r < 0 ? 32768.0 : 32767.0)));
            chunk[pos] = static_cast<unsigned char>(sl & 255);
            chunk[pos + 1] = static_cast<unsigned char>((sl >> 8) & 255);
            chunk[pos + 2] = static_cast<unsigned char>(sr & 255);
            chunk[pos + 3] = static_cast<unsigned char>((sr >> 8) & 255);
            pos += 4;
            idx++;
        }
        writer.Append(chunk.data(), static_cast<int>(pos));
    }
    writer.Commit();
    return AnalyzeAudioFile(path, bins);
}

void RunAudioJob(RenderJob& job) {
    static std::mutex mutex;
    std::lock_guard<std::mutex> lock(mutex);
    auto start = std::chrono::steady_clock::now();
    std::vector<std::string> created;
    try {
        Require(job.mode >= 0 && job.mode <= 6, "无效任务模式");
        Require(job.preset >= 0 && job.preset <= 2, "无效 EQ 预设");
        Require(job.soundFieldType >= 1 && job.soundFieldType <= 4, "无效声场模式");
        Require(std::isfinite(job.gainA) && std::isfinite(job.gainB) &&
            job.gainA >= 0 && job.gainA <= 1 && job.gainB >= 0 && job.gainB <= 1,
            "两路增益必须在 0–1 之间");

        std::string result = job.prefix + "-result.wav";
        std::string vocal = job.prefix + "-vocals.wav";
        std::string back = job.prefix + "-background.wav";
        for (const auto& path : {result, vocal, back}) {
            Require(path != job.inputA && path != job.inputB, "输出不可覆盖输入");
            FILE* existing = fopen(path.c_str(), "rb");
            if (existing) fclose(existing);
            Require(!existing, "输出已经存在，请使用新的任务前缀");
        }

        if (job.mode == 1 || job.mode == 4) {
            created = {vocal, back};
            Separate(job.inputA, vocal, back);
            job.paths = {vocal, back};
            job.labels = {"分离人声", "分离背景声"};
        }

        if (job.mode == 0 || job.mode == 5 || job.mode == 6) {
            created.push_back(result);
            RunSingleEffect(job.inputA, result, job.mode, job.preset, job.soundFieldType);
            job.paths.push_back(result);
            job.labels.push_back(job.mode == 0 ? "EQ 处理结果" : (job.mode == 5 ? "底噪抑制结果" : "声场处理结果"));
        } else if (job.mode == 2) {
            created.push_back(result);
            RunMixGraph(job, job.inputA, job.inputB, result, false, false);
            job.paths.push_back(result);
            job.labels.push_back("双素材混音");
        } else if (job.mode == 3) {
            created.push_back(result);
            RunMixGraph(job, job.inputA, job.inputB, result, job.cascadeEq, true);
            job.paths.push_back(result);
            job.labels.push_back("级联混音结果");
        } else if (job.mode == 4) {
            created.push_back(result);
            RunMixGraph(job, vocal, back, result, true, true);
            job.paths.push_back(result);
            job.labels.push_back("分离后重新混音");
        }

        for (const auto& path : job.paths) {
            job.stats.push_back(AnalyzeAudioFile(path, 72));
        }

        job.elapsedMs = std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::steady_clock::now() - start).count();
    } catch (const std::exception& error) {
        job.error = error.what();
        job.paths.clear();
        job.labels.clear();
        job.stats.clear();
        for (const auto& path : created) {
            remove(path.c_str());
            remove((path + ".part").c_str());
        }
    } catch (...) {
        job.error = "未知原生异常";
    }
}
