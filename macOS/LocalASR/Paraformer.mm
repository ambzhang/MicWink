#import <Foundation/Foundation.h>
#include "sherpa-onnx/c-api/c-api.h"
#include <algorithm>
#include <cstdio>
#include <memory>
#include <utility>
#include <vector>

using Interval = std::pair<int, int>;

static bool speechIntervals(const SherpaOnnxWave &wave, const char *vadModel,
                            std::vector<Interval> &intervals) {
    SherpaOnnxVadModelConfig config = {};
    config.sample_rate = wave.sample_rate;
    config.num_threads = 1;
    config.provider = "cpu";
    auto &silero = config.silero_vad;
    silero.model = vadModel;
    silero.threshold = 0.5;
    silero.min_silence_duration = 0.55;
    silero.min_speech_duration = 0.25;
    silero.max_speech_duration = 25;
    silero.window_size = 512;
    const auto *vad = SherpaOnnxCreateVoiceActivityDetector(&config, 90);
    if (!vad) return false;
    auto drain = [&] {
        while (!SherpaOnnxVoiceActivityDetectorEmpty(vad)) {
            const auto *segment = SherpaOnnxVoiceActivityDetectorFront(vad);
            int begin = std::max<int64_t>(0, segment->start - wave.sample_rate / 5);
            int end = std::min<int64_t>(wave.num_samples, segment->start + segment->n + wave.sample_rate / 5);
            if (!intervals.empty() && begin <= intervals.back().second + wave.sample_rate
                    && end - intervals.back().first <= 30 * wave.sample_rate) {
                intervals.back().second = std::max(intervals.back().second, end);
            } else {
                if (!intervals.empty()) begin = std::max(begin, intervals.back().second);
                if (end > begin) intervals.emplace_back(begin, end);
            }
            SherpaOnnxDestroySpeechSegment(segment);
            SherpaOnnxVoiceActivityDetectorPop(vad);
        }
    };
    for (int offset = 0; offset < wave.num_samples; offset += silero.window_size) {
        int length = std::min(silero.window_size, wave.num_samples - offset);
        SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad, wave.samples + offset, length);
        drain();
    }
    SherpaOnnxVoiceActivityDetectorFlush(vad);
    drain();
    SherpaOnnxDestroyVoiceActivityDetector(vad);
    return true;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 5) return 2;
        const auto *rawWave = SherpaOnnxReadWave(argv[2]);
        std::unique_ptr<const SherpaOnnxWave, decltype(&SherpaOnnxFreeWave)> wave(rawWave, SherpaOnnxFreeWave);
        if (!wave || wave->sample_rate != 16000 || wave->num_samples <= 0) return 3;
        std::vector<Interval> intervals;
        if (!speechIntervals(*wave, argv[4], intervals)) return 4;
        if (intervals.empty()) { puts("[]"); return 0; }
        SherpaOnnxOfflineRecognizerConfig config = {};
        config.feat_config.sample_rate = wave->sample_rate;
        config.feat_config.feature_dim = 80;
        config.model_config.tokens = argv[3];
        config.model_config.paraformer.model = argv[1];
        config.model_config.provider = "cpu";
        config.model_config.num_threads = 3;
        config.decoding_method = "greedy_search";
        const auto *raw = SherpaOnnxCreateOfflineRecognizer(&config);
        std::unique_ptr<const SherpaOnnxOfflineRecognizer, decltype(&SherpaOnnxDestroyOfflineRecognizer)>
            recognizer(raw, SherpaOnnxDestroyOfflineRecognizer);
        if (!recognizer) return 5;
        NSMutableArray *rows = [NSMutableArray array];
        for (auto [start, end] : intervals) {
            const auto *stream = SherpaOnnxCreateOfflineStream(recognizer.get());
            if (!stream) return 6;
            SherpaOnnxAcceptWaveformOffline(stream, wave->sample_rate, wave->samples + start, end - start);
            SherpaOnnxDecodeOfflineStream(recognizer.get(), stream);
            const auto *result = SherpaOnnxGetOfflineStreamResult(stream);
            NSString *text = result && result->text ? [NSString stringWithUTF8String:result->text] : nil;
            if (result) SherpaOnnxDestroyOfflineRecognizerResult(result);
            SherpaOnnxDestroyOfflineStream(stream);
            if (!text) return 7;
            if (text.length) [rows addObject:@{@"start":@(double(start) / wave->sample_rate),
                @"end":@(double(end) / wave->sample_rate), @"text":text}];
        }
        NSData *data = [NSJSONSerialization dataWithJSONObject:rows options:0 error:nil];
        return data && fwrite(data.bytes, 1, data.length, stdout) == data.length ? 0 : 8;
    }
}
