import AVFoundation
import Foundation

/// Громкость трека по времени: короткие окна, чтобы пульсации
/// под обложкой шли в такт музыке, а не по таймеру.
enum AudioEnvelope {
    /// Шаг одного значения в секундах.
    static let step: Double = 0.05
    /// Дольше этого не разбираем: визуально хватает, а декодирование не тормозит.
    private static let maxSeconds: Double = 360

    /// Возвращает огибающую громкости 0…1 с шагом `step`.
    static func build(for file: URL) -> [Float] {
        guard let audio = try? AVAudioFile(forReading: file) else { return [] }
        let format = audio.processingFormat
        let sampleRate = format.sampleRate
        guard sampleRate > 0, format.channelCount > 0 else { return [] }

        let windowFrames = AVAudioFrameCount(max(512, Int(sampleRate * step)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: windowFrames) else {
            return []
        }

        var values: [Float] = []
        let limit = min(audio.length, AVAudioFramePosition(sampleRate * maxSeconds))
        var read: AVAudioFramePosition = 0

        while read < limit {
            do {
                try audio.read(into: buffer)
            } catch {
                break
            }
            let frames = Int(buffer.frameLength)
            guard frames > 0 else { break }

            var sum: Float = 0
            if let channels = buffer.floatChannelData {
                let count = Int(format.channelCount)
                for channel in 0..<count {
                    let samples = channels[channel]
                    for index in 0..<frames {
                        let value = samples[index]
                        sum += value * value
                    }
                }
                sum /= Float(frames * Int(format.channelCount))
            }
            values.append(sqrt(max(0, sum)))
            read += AVAudioFramePosition(frames)
        }

        guard !values.isEmpty else { return [] }
        return normalize(values)
    }

    /// Приводит значения к 0…1 и слегка подтягивает тихие места,
    /// чтобы пульсация читалась и на спокойных треках.
    private static func normalize(_ values: [Float]) -> [Float] {
        let sorted = values.sorted()
        let peak = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.995))]
        guard peak > 0 else { return values.map { _ in 0 } }

        return values.map { value in
            let scaled = min(1, value / peak)
            return pow(scaled, 0.65)
        }
    }
}
