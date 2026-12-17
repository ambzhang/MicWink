using static MicWink.AppLanguage;
using System.Text;
using NAudio.Wave;
using NAudio.Wave.SampleProviders;
using SherpaOnnx;

namespace MicWink;

public static class Transcription
{
    private const int Rate = 16000;
    private const int FrameSize = 512;

    public static string Run(string path, string models, CancellationToken cancellationToken)
    {
        string FileInModels(string name)
        {
            var file = Path.Combine(models, name);
            if (!File.Exists(file)) throw new FileNotFoundException(Tr("缺少 Paraformer 模型文件 ", "Missing Paraformer file: ") + name);
            return file;
        }

        var config = new OfflineRecognizerConfig();
        config.FeatConfig.SampleRate = Rate;
        config.FeatConfig.FeatureDim = 80;
        config.ModelConfig.Paraformer.Model = FileInModels("paraformer-zh-int8.onnx");
        config.ModelConfig.Tokens = FileInModels("tokens.txt");
        config.ModelConfig.NumThreads = Math.Clamp(Environment.ProcessorCount / 2, 1, 3);
        config.ModelConfig.Provider = "cpu";
        config.DecodingMethod = "greedy_search";

        var vadConfig = new VadModelConfig();
        vadConfig.SampleRate = Rate;
        vadConfig.NumThreads = 1;
        vadConfig.Provider = "cpu";
        vadConfig.SileroVad.Model = FileInModels("silero-vad.onnx");
        vadConfig.SileroVad.Threshold = 0.5f;
        vadConfig.SileroVad.MinSilenceDuration = 0.55f;
        vadConfig.SileroVad.MinSpeechDuration = 0.25f;
        vadConfig.SileroVad.MaxSpeechDuration = 25;
        vadConfig.SileroVad.WindowSize = FrameSize;

        using var input = new WaveFileReader(path);
        ISampleProvider samples = new StandardWaveProvider(input).ToSampleProvider();
        if (samples.WaveFormat.Channels != 1) samples = new MonoSamples(samples);
        if (samples.WaveFormat.SampleRate != Rate) samples = new WdlResamplingSampleProvider(samples, Rate);
        using var vad = new VoiceActivityDetector(vadConfig, 90);
        using var recognizer = new OfflineRecognizer(config);
        var result = new StringBuilder();

        void DecodeReadySegments()
        {
            while (!vad.IsEmpty())
            {
                cancellationToken.ThrowIfCancellationRequested();
                var segment = vad.Front();
                vad.Pop();
                using var stream = recognizer.CreateStream();
                stream.AcceptWaveform(Rate, segment.Samples);
                recognizer.Decode(stream);
                var text = stream.Result.Text.Trim();
                if (text.Length == 0) continue;
                var time = TimeSpan.FromSeconds(segment.Start / (double)Rate);
                result.AppendLine($"[{(int)time.TotalMinutes:00}:{time.Seconds:00}] {text}");
            }
        }

        var frame = new float[FrameSize];
        int count;
        while ((count = samples.Read(frame, 0, frame.Length)) > 0)
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (count < frame.Length) Array.Clear(frame, count, frame.Length - count);
            vad.AcceptWaveform(frame);
            DecodeReadySegments();
        }
        vad.Flush();
        DecodeReadySegments();
        return result.Length > 0 ? result.ToString().TrimEnd()
            : throw new InvalidOperationException(Tr("这段录音里没有识别到人声。", "No speech detected in this recording."));
    }

    private sealed class StandardWaveProvider(WaveFileReader reader) : IWaveProvider
    {
        public WaveFormat WaveFormat { get; } = reader.WaveFormat.AsStandardWaveFormat();
        public int Read(byte[] buffer, int offset, int count) => reader.Read(buffer, offset, count);
    }

    private sealed class MonoSamples(ISampleProvider input) : ISampleProvider
    {
        private float[] interleaved = [];
        public WaveFormat WaveFormat { get; } = WaveFormat.CreateIeeeFloatWaveFormat(input.WaveFormat.SampleRate, 1);
        public int Read(float[] buffer, int offset, int count)
        {
            var channels = input.WaveFormat.Channels;
            if (interleaved.Length < count * channels) interleaved = new float[count * channels];
            var frames = input.Read(interleaved, 0, count * channels) / channels;
            for (int i = 0; i < frames; i++)
            {
                float sum = 0;
                for (int channel = 0; channel < channels; channel++) sum += interleaved[i * channels + channel];
                buffer[offset + i] = sum / channels;
            }
            return frames;
        }
    }
}
