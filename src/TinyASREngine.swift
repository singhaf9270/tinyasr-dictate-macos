import Foundation

enum TinyASREngineError: LocalizedError {
    case backendNotBuilt
    case modelFileMissing
    case modelNotLoaded
    case nativeError(String)

    var errorDescription: String? {
        switch self {
        case .backendNotBuilt:
            return "کتابخانه نیتیو Rust TinyASR (libtinyasr_bridge.dylib) پیدا نشد."
        case .modelFileMissing:
            return "فایل مدل en-fa.tzf یا silero_vad.onnx روی سیستم موجود نیست."
        case .modelNotLoaded:
            return "مدل en-fa.tzf در حافظه بارگذاری نشده است."
        case .nativeError(let msg):
            return msg
        }
    }
}

/// Manages Telegram's native TinyASR engine (dkaraush/tinyasr) with `en-fa.tzf` + `silero_vad.onnx`.
final class TinyASREngine {
    private let queue = DispatchQueue(label: "com.tinyasr.engine.serial", qos: .userInitiated)
    private var ffi: TinyASRFFI?

    private var engineHandle: UnsafeMutableRawPointer?
    private var activeStreamHandle: UnsafeMutableRawPointer?
    private var loadedASRPath: String?

    init() {
        _ = refreshBackend()
    }

    deinit {
        unloadModelSync()
    }

    @discardableResult
    func refreshBackend() -> NativeBackendStatus {
        return queue.sync {
            if ffi == nil {
                ffi = TinyASRFFI()
            }
            if let ffi = ffi {
                return .ffiReady(libraryPath: ffi.libraryPath, version: ffi.version)
            }
            return .notBuilt
        }
    }

    var isModelLoaded: Bool {
        queue.sync { engineHandle != nil }
    }

    func loadModel(
        asrURL: URL,
        vadURL: URL,
        paraURL: URL?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        queue.async { [weak self] in
            guard let self = self else { return }
            guard let ffi = self.ffi else {
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.backendNotBuilt)) }
                return
            }
            let fm = FileManager.default
            guard fm.fileExists(atPath: asrURL.path), fm.fileExists(atPath: vadURL.path) else {
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.modelFileMissing)) }
                return
            }

            if self.engineHandle != nil && self.loadedASRPath == asrURL.path {
                DispatchQueue.main.async { completion(.success(())) }
                return
            }

            self.unloadInternal()

            var errPtr: UnsafeMutablePointer<CChar>? = nil
            let validParaPath: String? = paraURL.flatMap { fm.fileExists(atPath: $0.path) ? $0.path : nil }

            let handle: UnsafeMutableRawPointer? = asrURL.path.withCString { cASR in
                vadURL.path.withCString { cVAD in
                    if let para = validParaPath {
                        return para.withCString { cPara in
                            ffi.engineLoad(cASR, cVAD, cPara, &errPtr)
                        }
                    } else {
                        return ffi.engineLoad(cASR, cVAD, nil, &errPtr)
                    }
                }
            }

            if let handle = handle {
                self.engineHandle = handle
                self.loadedASRPath = asrURL.path
                DispatchQueue.main.async { completion(.success(())) }
            } else {
                let msg = ffi.consumeCString(errPtr) ?? "بارگذاری مدل en-fa.tzf در موتور TinyASR ناموفق بود."
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.nativeError(msg))) }
            }
        }
    }

    func unloadModel(completion: (() -> Void)? = nil) {
        queue.async { [weak self] in
            self?.unloadInternal()
            DispatchQueue.main.async { completion?() }
        }
    }

    private func unloadModelSync() {
        queue.sync { unloadInternal() }
    }

    private func unloadInternal() {
        if let ffi = ffi {
            if let stream = activeStreamHandle {
                ffi.streamDestroy(stream)
                activeStreamHandle = nil
            }
            if let handle = engineHandle {
                ffi.engineUnload(handle)
                engineHandle = nil
            }
        }
        loadedASRPath = nil
    }

    // MARK: - Real-Time Streaming

    func beginStream(mode: SpeechLanguageMode, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else { return }
            guard let ffi = self.ffi else {
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.backendNotBuilt)) }
                return
            }
            guard let handle = self.engineHandle else {
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.modelNotLoaded)) }
                return
            }

            if let old = self.activeStreamHandle {
                ffi.streamDestroy(old)
                self.activeStreamHandle = nil
            }

            var errPtr: UnsafeMutablePointer<CChar>? = nil
            let stream: UnsafeMutableRawPointer? = mode.langsCSV.withCString { cLangs in
                mode.startLang.withCString { cStart in
                    ffi.streamCreate(handle, cLangs, cStart, &errPtr)
                }
            }

            if let stream = stream {
                self.activeStreamHandle = stream
                DispatchQueue.main.async { completion(.success(())) }
            } else {
                let msg = ffi.consumeCString(errPtr) ?? "ایجاد نشست استریم TinyASR ناموفق بود."
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.nativeError(msg))) }
            }
        }
    }

    func feedStreamChunk(_ samples: [Float], onPartial: @escaping (TranscriptionResult) -> Void) {
        guard !samples.isEmpty else { return }
        queue.async { [weak self] in
            guard let self = self, let ffi = self.ffi, let stream = self.activeStreamHandle else { return }
            let jsonPtr: UnsafeMutablePointer<CChar>? = samples.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return nil }
                return ffi.streamAcceptPCM32(stream, base, buf.count)
            }
            if let raw = ffi.consumeCString(jsonPtr), !raw.isEmpty {
                let parsed = Self.parseOutput(raw, defaultFinal: false)
                DispatchQueue.main.async {
                    onPartial(parsed)
                }
            }
        }
    }

    func finalizeStream(completion: @escaping (Result<TranscriptionResult, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else { return }
            guard let ffi = self.ffi, let stream = self.activeStreamHandle else {
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.modelNotLoaded)) }
                return
            }

            let jsonPtr = ffi.streamFinalize(stream)
            ffi.streamDestroy(stream)
            self.activeStreamHandle = nil

            let raw = ffi.consumeCString(jsonPtr) ?? ""
            let parsed = Self.parseOutput(raw, defaultFinal: true)
            DispatchQueue.main.async {
                completion(.success(parsed))
            }
        }
    }

    func cancelStream() {
        queue.async { [weak self] in
            guard let self = self, let ffi = self.ffi else { return }
            if let stream = self.activeStreamHandle {
                ffi.streamDestroy(stream)
                self.activeStreamHandle = nil
            }
        }
    }

    // MARK: - Offline Audio File Transcription

    func transcribePCM(
        samples: [Float],
        mode: SpeechLanguageMode,
        completion: @escaping (Result<TranscriptionResult, Error>) -> Void
    ) {
        queue.async { [weak self] in
            guard let self = self else { return }
            guard let ffi = self.ffi else {
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.backendNotBuilt)) }
                return
            }
            guard let handle = self.engineHandle else {
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.modelNotLoaded)) }
                return
            }
            guard !samples.isEmpty else {
                DispatchQueue.main.async { completion(.success(TranscriptionResult(text: "", isFinal: true))) }
                return
            }

            var errPtr: UnsafeMutablePointer<CChar>? = nil
            let jsonPtr: UnsafeMutablePointer<CChar>? = samples.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return nil }
                return mode.langsCSV.withCString { cLangs in
                    mode.startLang.withCString { cStart in
                        ffi.transcribePCM32(handle, base, buf.count, cLangs, cStart, &errPtr)
                    }
                }
            }

            if let err = ffi.consumeCString(errPtr), !err.isEmpty {
                DispatchQueue.main.async { completion(.failure(TinyASREngineError.nativeError(err))) }
                return
            }

            let raw = ffi.consumeCString(jsonPtr) ?? ""
            let parsed = Self.parseOutput(raw, defaultFinal: true)
            DispatchQueue.main.async { completion(.success(parsed)) }
        }
    }

    private static func parseOutput(_ raw: String, defaultFinal: Bool) -> TranscriptionResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return TranscriptionResult(text: "", isFinal: defaultFinal)
        }
        if let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(TranscriptionResult.self, from: data) {
            return TranscriptionResult(
                text: decoded.text.trimmingCharacters(in: .whitespacesAndNewlines),
                isFinal: decoded.isFinal || defaultFinal,
                lang: decoded.lang,
                words: decoded.words
            )
        }
        return TranscriptionResult(text: trimmed, isFinal: defaultFinal)
    }
}
