// SPDX-License-Identifier: Apache-2.0
// ArkTS → N-API → 后台线程 → audio_pipeline.cpp。此文件负责语言桥接。
#include <napi/native_api.h>
#include "audio_pipeline.h"
#include <memory>

namespace {
struct AsyncJob {
    RenderJob audio;
    napi_async_work work{};
    napi_deferred deferred{};
};

struct AsyncAnalyze {
    std::string path;
    int bins = 72;
    AudioStats stat;
    std::string error;
    napi_async_work work{};
    napi_deferred deferred{};
};

struct AsyncRhythm {
    std::string path;
    double durationSec = 10.0;
    int bins = 72;
    AudioStats stat;
    std::string error;
    napi_async_work work{};
    napi_deferred deferred{};
};

napi_value Text(napi_env env, const std::string& text) {
    napi_value v;
    napi_create_string_utf8(env, text.c_str(), text.size(), &v);
    return v;
}

napi_value BoolVal(napi_env env, bool b) {
    napi_value v;
    napi_get_boolean(env, b, &v);
    return v;
}

napi_value DoubleVal(napi_env env, double d) {
    napi_value v;
    napi_create_double(env, d, &v);
    return v;
}

napi_value IntVal(napi_env env, int32_t n) {
    napi_value v;
    napi_create_int32(env, n, &v);
    return v;
}

napi_value BuildStatObject(napi_env env, const AudioStats& st) {
    napi_value obj, wave;
    napi_create_object(env, &obj);
    napi_create_array_with_length(env, st.waveform.size(), &wave);
    for (size_t i = 0; i < st.waveform.size(); ++i) {
        napi_set_element(env, wave, i, DoubleVal(env, st.waveform[i]));
    }
    napi_set_named_property(env, obj, "durationSec", DoubleVal(env, st.durationSec));
    napi_set_named_property(env, obj, "rmsDb", DoubleVal(env, st.rmsDb));
    napi_set_named_property(env, obj, "peak", DoubleVal(env, st.peak));
    napi_set_named_property(env, obj, "clipped", IntVal(env, st.clipped));
    napi_set_named_property(env, obj, "bytes", DoubleVal(env, static_cast<double>(st.bytes)));
    napi_set_named_property(env, obj, "waveform", wave);
    return obj;
}

bool GetPath(napi_env env, napi_value value, std::string& out) {
    char buffer[4096];
    size_t n = 0;
    if (napi_get_value_string_utf8(env, value, buffer, sizeof(buffer), &n) != napi_ok || n >= 4095) return false;
    out.assign(buffer, n);
    return out.find('\0') == std::string::npos;
}

void ExecuteRun(napi_env, void* data) {
    RunAudioJob(static_cast<AsyncJob*>(data)->audio);
}

void CompleteRun(napi_env env, napi_status status, void* data) {
    std::unique_ptr<AsyncJob> j(static_cast<AsyncJob*>(data));
    auto& a = j->audio;
    if (status != napi_ok && a.error.empty()) a.error = "后台任务被取消";
    if (!a.error.empty()) {
        napi_value error;
        napi_create_error(env, nullptr, Text(env, a.error), &error);
        napi_reject_deferred(env, j->deferred, error);
    } else {
        napi_value result, paths, labels, statsArr;
        napi_create_object(env, &result);
        napi_create_array(env, &paths);
        napi_create_array(env, &labels);
        napi_create_array(env, &statsArr);
        for (size_t i = 0; i < a.paths.size(); ++i) {
            napi_set_element(env, paths, i, Text(env, a.paths[i]));
            napi_set_element(env, labels, i, Text(env, a.labels[i]));
            if (i < a.stats.size()) {
                napi_set_element(env, statsArr, i, BuildStatObject(env, a.stats[i]));
            }
        }
        napi_set_named_property(env, result, "paths", paths);
        napi_set_named_property(env, result, "labels", labels);
        napi_set_named_property(env, result, "stats", statsArr);
        napi_set_named_property(env, result, "elapsedMs", DoubleVal(env, static_cast<double>(a.elapsedMs)));
        napi_resolve_deferred(env, j->deferred, result);
    }
    napi_delete_async_work(env, j->work);
}

napi_value Run(napi_env env, napi_callback_info info) {
    size_t argc = 9;
    napi_value args[9];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    auto j = std::make_unique<AsyncJob>();
    auto& a = j->audio;
    if (argc < 7 || !GetPath(env, args[0], a.inputA) || !GetPath(env, args[1], a.inputB) ||
        !GetPath(env, args[2], a.prefix) ||
        napi_get_value_int32(env, args[3], &a.mode) != napi_ok ||
        napi_get_value_int32(env, args[4], &a.preset) != napi_ok ||
        napi_get_value_double(env, args[5], &a.gainA) != napi_ok ||
        napi_get_value_double(env, args[6], &a.gainB) != napi_ok ||
        a.inputA.empty() || a.prefix.empty()) {
        napi_throw_type_error(env, nullptr,
            "run(inputA,inputB,outputPrefix,mode,preset,gainA,gainB[,soundFieldType,cascadeEq])");
        return nullptr;
    }
    if (argc >= 8) {
        int32_t fieldType = 1;
        if (napi_get_value_int32(env, args[7], &fieldType) == napi_ok) a.soundFieldType = fieldType;
    }
    if (argc >= 9) {
        bool cEq = true;
        if (napi_get_value_bool(env, args[8], &cEq) == napi_ok) a.cascadeEq = cEq;
    }

    napi_value promise, name = Text(env, "AudioSuiteOfflineJob");
    if (napi_create_promise(env, &j->deferred, &promise) != napi_ok) return nullptr;
    auto status = napi_create_async_work(env, nullptr, name, ExecuteRun, CompleteRun, j.get(), &j->work);
    if (status == napi_ok) status = napi_queue_async_work(env, j->work);
    if (status != napi_ok) {
        if (j->work) napi_delete_async_work(env, j->work);
        napi_value error;
        napi_create_error(env, nullptr, Text(env, "无法启动后台任务"), &error);
        napi_reject_deferred(env, j->deferred, error);
        return promise;
    }
    j.release();
    return promise;
}

napi_value CheckCapabilities(napi_env env, napi_callback_info) {
    DeviceCapabilities cap = QueryDeviceCapabilities();
    napi_value obj;
    napi_create_object(env, &obj);
    napi_set_named_property(env, obj, "eq", BoolVal(env, cap.eq));
    napi_set_named_property(env, obj, "separation", BoolVal(env, cap.separation));
    napi_set_named_property(env, obj, "mixer", BoolVal(env, cap.mixer));
    napi_set_named_property(env, obj, "soundField", BoolVal(env, cap.soundField));
    napi_set_named_property(env, obj, "noiseReduction", BoolVal(env, cap.noiseReduction));
    return obj;
}

void ExecuteAnalyze(napi_env, void* data) {
    auto* a = static_cast<AsyncAnalyze*>(data);
    try {
        a->stat = AnalyzeAudioFile(a->path, a->bins);
    } catch (const std::exception& e) {
        a->error = e.what();
    } catch (...) {
        a->error = "音频统计失败";
    }
}

void CompleteAnalyze(napi_env env, napi_status status, void* data) {
    std::unique_ptr<AsyncAnalyze> a(static_cast<AsyncAnalyze*>(data));
    if (status != napi_ok && a->error.empty()) a->error = "统计任务被取消";
    if (!a->error.empty()) {
        napi_value error;
        napi_create_error(env, nullptr, Text(env, a->error), &error);
        napi_reject_deferred(env, a->deferred, error);
    } else {
        napi_resolve_deferred(env, a->deferred, BuildStatObject(env, a->stat));
    }
    napi_delete_async_work(env, a->work);
}

napi_value AnalyzeAudio(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    auto a = std::make_unique<AsyncAnalyze>();
    if (argc < 1 || !GetPath(env, args[0], a->path) || a->path.empty()) {
        napi_throw_type_error(env, nullptr, "analyzeAudio(filePath[,bins])");
        return nullptr;
    }
    if (argc >= 2) {
        int32_t bins = 72;
        if (napi_get_value_int32(env, args[1], &bins) == napi_ok) a->bins = bins;
    }
    napi_value promise, name = Text(env, "AudioSuiteAnalyze");
    if (napi_create_promise(env, &a->deferred, &promise) != napi_ok) return nullptr;
    auto status = napi_create_async_work(env, nullptr, name, ExecuteAnalyze, CompleteAnalyze, a.get(), &a->work);
    if (status == napi_ok) status = napi_queue_async_work(env, a->work);
    if (status != napi_ok) {
        if (a->work) napi_delete_async_work(env, a->work);
        napi_value error;
        napi_create_error(env, nullptr, Text(env, "无法启动音频分析"), &error);
        napi_reject_deferred(env, a->deferred, error);
        return promise;
    }
    a.release();
    return promise;
}

void ExecuteRhythm(napi_env, void* data) {
    auto* r = static_cast<AsyncRhythm*>(data);
    try {
        r->stat = GenerateRhythmWavFile(r->path, r->durationSec, r->bins);
    } catch (const std::exception& e) {
        r->error = e.what();
    } catch (...) {
        r->error = "生成节奏素材失败";
    }
}

void CompleteRhythm(napi_env env, napi_status status, void* data) {
    std::unique_ptr<AsyncRhythm> r(static_cast<AsyncRhythm*>(data));
    if (status != napi_ok && r->error.empty()) r->error = "生成任务被取消";
    if (!r->error.empty()) {
        napi_value error;
        napi_create_error(env, nullptr, Text(env, r->error), &error);
        napi_reject_deferred(env, r->deferred, error);
    } else {
        napi_resolve_deferred(env, r->deferred, BuildStatObject(env, r->stat));
    }
    napi_delete_async_work(env, r->work);
}

napi_value GenerateRhythm(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    auto r = std::make_unique<AsyncRhythm>();
    if (argc < 1 || !GetPath(env, args[0], r->path) || r->path.empty()) {
        napi_throw_type_error(env, nullptr, "generateRhythm(outputPath[,durationSec])");
        return nullptr;
    }
    if (argc >= 2) {
        double dur = 10.0;
        if (napi_get_value_double(env, args[1], &dur) == napi_ok) r->durationSec = dur;
    }
    napi_value promise, name = Text(env, "AudioSuiteRhythm");
    if (napi_create_promise(env, &r->deferred, &promise) != napi_ok) return nullptr;
    auto status = napi_create_async_work(env, nullptr, name, ExecuteRhythm, CompleteRhythm, r.get(), &r->work);
    if (status == napi_ok) status = napi_queue_async_work(env, r->work);
    if (status != napi_ok) {
        if (r->work) napi_delete_async_work(env, r->work);
        napi_value error;
        napi_create_error(env, nullptr, Text(env, "无法启动节奏生成"), &error);
        napi_reject_deferred(env, r->deferred, error);
        return promise;
    }
    r.release();
    return promise;
}

napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor props[] = {
        {"run", nullptr, Run, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"checkCapabilities", nullptr, CheckCapabilities, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"analyzeAudio", nullptr, AnalyzeAudio, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"generateRhythm", nullptr, GenerateRhythm, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, sizeof(props) / sizeof(props[0]), props);
    return exports;
}
} // namespace

static napi_module module = {1, 0, nullptr, Init, "entry", nullptr, {0}};
extern "C" __attribute__((constructor)) void Register() { napi_module_register(&module); }
