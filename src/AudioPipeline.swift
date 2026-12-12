import Foundation
import AVFoundation

enum AudioPipelineError: LocalizedError {
    case invalidInputFormat
    case converterCreationFailed
    case fileDecodeFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidInputFormat:
            return "فرمت ورودی میکروفون نامعتبر است. اتصال میکروفون را بررسی کنید."
        case .converterCreationFailed:
            return "خطا در ساخت مبدل صوتی 16kHz Mono PCM."
        case .fileDecodeFailed(let detail):
            return "خطا در خواندن فایل صوتی: \(detail)"
        }
    }
}

/// Real-time 16kHz Mono Float32 PCM capture via AVAudioEngine + offline audio file decoder.
final class AudioPipeline {
    static let targetSampleRate: Double = 16000.0

    private var engine: AVAudioEngine?
    private var startDate: Date?
    private var isRunning = false

    var onPCMChunk: (([Float]) -> Void)?
    var onMeterUpdate: ((Float, TimeInterval) -> Void)?

    static func defaultMicrophoneName() -> String {
        AVCaptureDevice.default(for: .audio)?.localizedName ?? "Default Microphone"
    }

    static func authorizationStatus() -> AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func requestPermission(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async {
                completion(granted)
            }
        }
    }

    func startStreaming() throws {
        stopInternal()

        let audioEngine = AVAudioEngine()
        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioPipelineError.invalidInputFormat
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Self.targetSampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw AudioPipelineError.converterCreationFailed
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioPipelineError.converterCreationFailed
        }

        let bufferSize: AVAudioFrameCount = max(1024, AVAudioFrameCount(inputFormat.sampleRate * 0.08)) // ~80ms live chunks
        startDate = Date()

        inputNode.installTap(onBus: 0, bufferSize: bufferSize, format: inputFormat) { [weak self] buffer, _ in
            guard let self = self else { return }

            let ratio = Self.targetSampleRate / inputFormat.sampleRate
            let estimatedFrames = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 16
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: estimatedFrames) else {
                return
            }

            var conversionError: NSError?
            var providedInput = false
            let status = converter.convert(to: outBuffer, error: &conversionError) { _, outStatus in
                if providedInput {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                providedInput = true
                outStatus.pointee = .haveData
                return buffer
            }

            guard status != .error, conversionError == nil, outBuffer.frameLength > 0,
                  let floatChannel = outBuffer.floatChannelData?[0] else {
                return
            }

            let count = Int(outBuffer.frameLength)
            let chunk = Array(UnsafeBufferPointer(start: floatChannel, count: count))

            var sumSq: Float = 0.0
            for s in chunk {
                sumSq += s * s
            }
            let rms = sqrt(sumSq / Float(max(1, count)))
            let db = 20.0 * log10(max(rms, 1e-6))
            let minDb: Float = -52.0
            let clamped = max(minDb, min(0.0, db))
            let normalized = (clamped - minDb) / abs(minDb)
            let elapsed = Date().timeIntervalSince(self.startDate ?? Date())

            self.onPCMChunk?(chunk)

            DispatchQueue.main.async {
                self.onMeterUpdate?(normalized, elapsed)
            }
        }

        audioEngine.prepare()
        try audioEngine.start()
        self.engine = audioEngine
        self.isRunning = true
    }

    func stopStreaming() -> TimeInterval {
        let duration = max(0.1, Date().timeIntervalSince(startDate ?? Date()))
        stopInternal()
        return duration
    }

    func cancelStreaming() {
        stopInternal()
    }

    private func stopInternal() {
        if let eng = engine {
            eng.inputNode.removeTap(onBus: 0)
            eng.stop()
            engine = nil
        }
        isRunning = false
        startDate = nil
    }

    static func decodeAudioFile(at url: URL) throws -> (samples: [Float], duration: TimeInterval) {
        let audioFile: AVAudioFile
        do {
            audioFile = try AVAudioFile(forReading: url)
        } catch {
            throw AudioPipelineError.fileDecodeFailed(error.localizedDescription)
        }

        let sourceFormat = audioFile.processingFormat
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw AudioPipelineError.converterCreationFailed
        }

        guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw AudioPipelineError.converterCreationFailed
        }

        let readChunkFrames: AVAudioFrameCount = 16384
        let ratio = targetSampleRate / max(1.0, sourceFormat.sampleRate)
        let outCapacity = AVAudioFrameCount(ceil(Double(readChunkFrames) * ratio)) + 64

        guard let inBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: readChunkFrames),
              let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
            throw AudioPipelineError.converterCreationFailed
        }

        var resultSamples: [Float] = []
        let expectedTotal = Int(Double(audioFile.length) * ratio) + 1024
        resultSamples.reserveCapacity(max(16000, expectedTotal))

        var reachedEOF = false
        while !reachedEOF {
            var convError: NSError?
            outBuffer.frameLength = 0

            let status = converter.convert(to: outBuffer, error: &convError) { _, outStatus in
                if reachedEOF {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    inBuffer.frameLength = 0
                    try audioFile.read(into: inBuffer, frameCount: readChunkFrames)
                    if inBuffer.frameLength == 0 {
                        reachedEOF = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return inBuffer
                } catch {
                    reachedEOF = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
            }

            if let convError = convError {
                throw AudioPipelineError.fileDecodeFailed(convError.localizedDescription)
            }

            if outBuffer.frameLength > 0, let channel = outBuffer.floatChannelData?[0] {
                let slice = UnsafeBufferPointer(start: channel, count: Int(outBuffer.frameLength))
                resultSamples.append(contentsOf: slice)
            }

            if status == .endOfStream || status == .error {
                break
            }
        }

        let duration = Double(resultSamples.count) / targetSampleRate
        return (resultSamples, max(0.1, duration))
    }
}
