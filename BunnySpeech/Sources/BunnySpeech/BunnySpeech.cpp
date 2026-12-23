#include "BunnySpeech.h"
#include "onnxruntime_cxx_api.h"

#include <cstdlib>
#include <cstring>

struct BunnySpeech {
    Ort::Env env{ORT_LOGGING_LEVEL_ERROR, "bunny"};
    Ort::Session session{nullptr};
};

BunnySpeech *bunny_speech_open(const char *path, int threads) {
    BunnySpeech *speech = nullptr;
    try {
        speech = new BunnySpeech();
        Ort::SessionOptions options;
        options.SetIntraOpNumThreads(threads);
        speech->session = Ort::Session(speech->env, path, options);
        return speech;
    } catch (...) {
        delete speech;
        return nullptr;
    }
}

size_t bunny_speech_make(BunnySpeech *speech, const int64_t *ids, size_t count, const float *style, float speed, float **out) {
    *out = nullptr;
    try {
        auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        const int64_t idShape[] = {1, static_cast<int64_t>(count)}, styleShape[] = {1, 256}, speedShape[] = {1};
        Ort::Value inputs[] = {
            Ort::Value::CreateTensor<int64_t>(memory, const_cast<int64_t *>(ids), count, idShape, 2),
            Ort::Value::CreateTensor<float>(memory, const_cast<float *>(style), 256, styleShape, 2),
            Ort::Value::CreateTensor<float>(memory, &speed, 1, speedShape, 1),
        };
        const char *inputNames[] = {"input_ids", "style", "speed"}, *outputNames[] = {"waveform"};
        auto result = speech->session.Run(Ort::RunOptions{nullptr}, inputNames, inputs, 3, outputNames, 1);
        const size_t samples = result[0].GetTensorTypeAndShapeInfo().GetElementCount();
        auto *copy = static_cast<float *>(malloc(samples * sizeof(float)));
        if (copy == nullptr) return 0;
        memcpy(copy, result[0].GetTensorData<float>(), samples * sizeof(float));
        *out = copy;
        return samples;
    } catch (...) {
        return 0;
    }
}

void bunny_speech_free_samples(float *samples) { free(samples); }
void bunny_speech_close(BunnySpeech *speech) { delete speech; }
