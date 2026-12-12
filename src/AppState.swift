import Cocoa
import SwiftUI
import AVFoundation
import ServiceManagement
import UniformTypeIdentifiers

final class AppState: ObservableObject {
    static let shared = AppState()

    // Navigation & UI Language
    @Published var selectedTab: AppTab = .dashboard
    @Published var uiLanguage: UILanguage = .fa {
        didSet { saveSettings() }
    }
    @Published var speechLanguageMode: SpeechLanguageMode = .autoFaEn {
        didSet {
            saveSettings()
            onStatusChanged?()
        }
    }

    // View-local state hosted here (avoids SwiftUIMacros.StateMacro on bare swiftc)
    @Published var isFileDropTargeted: Bool = false
    @Published var historySearchText: String = ""
    @Published var expandedHistoryID: UUID? = nil

    // Dictation Runtime State
    @Published var phase: DictationPhase = .idle
    @Published var audioLevel: Float = 0.0
    @Published var recordingDuration: TimeInterval = 0.0
    @Published var liveWaveformBars: [CGFloat] = Array(repeating: 0.14, count: 14)
    @Published var livePartialText: String = ""
    @Published var liveDetectedLang: String = ""
    @Published var livePartialWords: [WordTimestamp] = []

    // Native Engine & Model Cache State
    @Published var backendStatus: NativeBackendStatus = .notBuilt
    @Published var isASRModelDownloaded: Bool = false
    @Published var isVADModelDownloaded: Bool = false
    @Published var isParaModelDownloaded: Bool = false
    @Published var asrFileSizeBytes: Int64 = 0
    @Published var vadFileSizeBytes: Int64 = 0
    @Published var isModelLoadedInRAM: Bool = false
    @Published var isLoadingModel: Bool = false
    @Published var downloadProgress: DownloadProgressInfo? = nil
    @Published var downloadError: String? = nil
    @Published var customModelURL: String = "" {
        didSet { saveSettings() }
    }
    @Published var autoDownloadOnFirstRecord: Bool = true {
        didSet { saveSettings() }
    }
    @Published var autoUnloadInterval: AutoUnloadInterval = .fifteenMinutes {
        didSet {
            saveSettings()
            resetIdleUnloadTimer()
        }
    }

    // Audio File Transcription State
    @Published var isTranscribingFile: Bool = false
    @Published var selectedAudioFileName: String = ""
    @Published var fileTranscriptionResult: TranscriptionResult? = nil
    @Published var fileTranscriptionDuration: Double = 0
    @Published var fileTranscriptionError: String? = nil

    // Behavior & Shortcut Settings
    @Published var hotkeyPreset: HotkeyPreset = .optionSpace {
        didSet {
            saveSettings()
            registerHotkey()
        }
    }
    @Published var hotkeyRegistered: Bool = false
    @Published var hudPosition: HUDPosition = .bottom {
        didSet { saveSettings() }
    }
    @Published var playSounds: Bool = true {
        didSet { saveSettings() }
    }
    @Published var restoreClipboard: Bool = true {
        didSet { saveSettings() }
    }
    @Published var appendTrailingSpace: Bool = true {
        didSet { saveSettings() }
    }
    @Published var launchAtLogin: Bool = false

    // Permissions & System Status
    @Published var micAuthorized: Bool = false
    @Published var accessibilityTrusted: Bool = false
    @Published var activeMicrophoneName: String = ""

    // History, Scratchpad & Logs
    @Published var history: [HistoryItem] = []
    @Published var scratchpadText: String = ""
    @Published var recentLogs: String = ""

    var onStatusChanged: (() -> Void)?
    var onHUDUpdate: (() -> Void)?

    private let audioPipeline = AudioPipeline()
    private let engine = TinyASREngine()
    private let downloader = ModelDownloader()

    private var pendingRecordAfterDownload = false
    private var permissionPollTimer: Timer?
    private var idleUnloadTimer: Timer?
    private var hudDismissWorkItem: DispatchWorkItem?

    var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("TinyASRDictate", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    var modelsDir: URL {
        let dir = appSupportDir.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    var enFaModelURL: URL { modelsDir.appendingPathComponent(TinyASRModelSpec.asrFilename) }
    var vadModelURL: URL { modelsDir.appendingPathComponent(TinyASRModelSpec.vadFilename) }
    var paraModelURL: URL { modelsDir.appendingPathComponent(TinyASRModelSpec.paraFilename) }

    var historyFileURL: URL { appSupportDir.appendingPathComponent("history.json") }

    var logFileURL: URL {
        let logs = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        return logs.appendingPathComponent("TinyASRDictate.log")
    }

    var isModelBundleReadyOnDisk: Bool {
        isASRModelDownloaded && isVADModelDownloaded
    }

    var formattedTotalModelSize: String {
        let total = asrFileSizeBytes + vadFileSizeBytes
        let mb = Double(total) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    private init() {
        loadSettings()
        loadHistory()
        setupAudioPipeline()
        setupDownloader()
        refreshSystemStatus()
        registerHotkey()
        startPermissionWatcher()
        appendLog("TinyASR Dictate Pro v3.1 (Telegram TinyASR Native) launched.")
    }

    func t(_ fa: String, _ en: String) -> String {
        uiLanguage == .fa ? fa : en
    }

    // MARK: - Setup

    private func setupAudioPipeline() {
        audioPipeline.onMeterUpdate = { [weak self] level, elapsed in
            guard let self = self else { return }
            self.audioLevel = level
            self.recordingDuration = elapsed
            var bars = self.liveWaveformBars
            bars.removeFirst()
            let boosted = min(1.0, max(0.12, CGFloat(level) * 1.15 + CGFloat.random(in: -0.04...0.06)))
            bars.append(boosted)
            self.liveWaveformBars = bars
        }

        audioPipeline.onPCMChunk = { [weak self] samples in
            guard let self = self else { return }
            self.engine.feedStreamChunk(samples) { [weak self] partial in
                guard let self = self else { return }
                if case .recording = self.phase {
                    if !partial.text.isEmpty {
                        self.livePartialText = partial.text
                        self.livePartialWords = partial.words
                    }
                    if !partial.lang.isEmpty {
                        self.liveDetectedLang = partial.lang.uppercased()
                    }
                    self.onHUDUpdate?()
                }
            }
        }
    }

    private func setupDownloader() {
        downloader.onLog = { [weak self] msg in
            self?.appendLog("[Downloader] \(msg)")
        }

        downloader.onProgress = { [weak self] info in
            guard let self = self else { return }
            self.downloadProgress = info
            self.downloadError = nil
            if self.pendingRecordAfterDownload {
                self.phase = .downloadingModel(info)
                self.onStatusChanged?()
                self.onHUDUpdate?()
            }
        }

        downloader.onFinished = { [weak self] result in
            guard let self = self else { return }
            self.downloadProgress = nil
            let shouldAutoRecord = self.pendingRecordAfterDownload
            self.pendingRecordAfterDownload = false

            switch result {
            case .success:
                self.downloadError = nil
                self.refreshModelFileStatus()
                self.appendLog("Model bundle cached (\(self.formattedTotalModelSize)).")
                if shouldAutoRecord {
                    self.loadModelAndStartRecording()
                } else if self.backendStatus.isAvailable {
                    self.loadModelIntoRAM()
                }
            case .failure(let error):
                self.downloadError = error.localizedDescription
                self.appendLog("Model download failed: \(error.localizedDescription)")
                if shouldAutoRecord {
                    self.showTransientPhase(.error(error.localizedDescription), duration: 4.5)
                }
            }
        }
    }

    private func startPermissionWatcher() {
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if !self.accessibilityTrusted || !self.micAuthorized {
                self.refreshPermissions()
            }
        }
    }

    func registerHotkey() {
        hotkeyRegistered = HotkeyManager.shared.register(preset: hotkeyPreset) { [weak self] in
            self?.toggleDictation()
        }
        onStatusChanged?()
    }

    // MARK: - Dictation Flow (Auto-Downloads en-fa.tzf + silero_vad.onnx on First Record)

    func toggleDictation() {
        switch phase {
        case .recording:
            stopRecordingAndFinalize()
        case .downloadingModel:
            cancelModelDownload()
        case .loadingModel, .finalizing:
            break
        case .idle, .success, .error:
            startRecordingFlow()
        }
    }

    func startRecordingFlow() {
        hudDismissWorkItem?.cancel()
        refreshSystemStatus()

        switch AudioPipeline.authorizationStatus() {
        case .authorized:
            proceedAfterMicPermission()
        case .notDetermined:
            AudioPipeline.requestPermission { [weak self] granted in
                self?.refreshPermissions()
                if granted {
                    self?.proceedAfterMicPermission()
                } else {
                    self?.showTransientPhase(
                        .error(self?.t("دسترسی میکروفون داده نشد", "Microphone access denied") ?? ""),
                        duration: 3.0
                    )
                }
            }
        case .denied, .restricted:
            showTransientPhase(
                .error(t("مجوز میکروفون را از تنظیمات مک فعال کنید", "Enable Microphone permission in macOS Settings")),
                duration: 3.5
            )
        @unknown default:
            break
        }
    }

    private func proceedAfterMicPermission() {
        if !isModelBundleReadyOnDisk {
            if autoDownloadOnFirstRecord {
                appendLog("First-time record: auto-downloading en-fa.tzf + silero_vad.onnx...")
                pendingRecordAfterDownload = true
                downloadEnFaModel()
                return
            } else {
                showTransientPhase(
                    .error(t("مدل en-fa.tzf هنوز دانلود نشده است", "en-fa.tzf is not downloaded yet")),
                    duration: 3.2
                )
                return
            }
        }

        if !backendStatus.isAvailable {
            showTransientPhase(
                .error(t("کتابخانه نیتیو Rust TinyASR در باندل یافت نشد", "Native Rust TinyASR library not found")),
                duration: 4.0
            )
            return
        }

        loadModelAndStartRecording()
    }

    private func loadModelAndStartRecording() {
        if !backendStatus.isAvailable {
            showTransientPhase(
                .error(t("مدل دانلود شد ولی کتابخانه نیتیو Rust موجود نیست", "Model downloaded, native Rust library missing")),
                duration: 4.0
            )
            return
        }

        if isModelLoadedInRAM {
            beginAudioCaptureAndStream()
            return
        }

        phase = .loadingModel
        isLoadingModel = true
        onStatusChanged?()
        onHUDUpdate?()

        engine.loadModel(asrURL: enFaModelURL, vadURL: vadModelURL, paraURL: paraModelURL) { [weak self] result in
            guard let self = self else { return }
            self.isLoadingModel = false
            switch result {
            case .success:
                self.isModelLoadedInRAM = true
                self.appendLog("Loaded en-fa.tzf + silero_vad.onnx into native TinyASR engine.")
                self.beginAudioCaptureAndStream()
            case .failure(let error):
                self.isModelLoadedInRAM = false
                self.appendLog("Model load failed: \(error.localizedDescription)")
                self.showTransientPhase(.error(error.localizedDescription), duration: 4.0)
            }
        }
    }

    private func beginAudioCaptureAndStream() {
        idleUnloadTimer?.invalidate()
        livePartialText = ""
        liveDetectedLang = speechLanguageMode.shortBadge
        livePartialWords = []
        liveWaveformBars = Array(repeating: 0.14, count: 14)
        recordingDuration = 0

        engine.beginStream(mode: speechLanguageMode) { [weak self] streamResult in
            guard let self = self else { return }
            switch streamResult {
            case .failure(let err):
                self.appendLog("Stream init error: \(err.localizedDescription)")
                self.showTransientPhase(.error(err.localizedDescription), duration: 3.5)
            case .success:
                do {
                    try self.audioPipeline.startStreaming()
                    self.phase = .recording
                    self.playSound("Tink")
                    self.onStatusChanged?()
                    self.onHUDUpdate?()
                } catch {
                    self.engine.cancelStream()
                    self.appendLog("AudioPipeline start failed: \(error.localizedDescription)")
                    self.showTransientPhase(.error(error.localizedDescription), duration: 3.5)
                }
            }
        }
    }

    func cancelRecording() {
        if case .downloadingModel = phase {
            cancelModelDownload()
            return
        }
        guard phase == .recording else { return }
        audioPipeline.cancelStreaming()
        engine.cancelStream()
        phase = .idle
        audioLevel = 0
        recordingDuration = 0
        livePartialText = ""
        livePartialWords = []
        onStatusChanged?()
        onHUDUpdate?()
        resetIdleUnloadTimer()
    }

    func stopRecordingAndFinalize() {
        guard phase == .recording else { return }
        let duration = audioPipeline.stopStreaming()
        phase = .finalizing
        audioLevel = 0
        playSound("Pop")
        onStatusChanged?()
        onHUDUpdate?()

        engine.finalizeStream { [weak self] result in
            guard let self = self else { return }
            self.resetIdleUnloadTimer()

            switch result {
            case .success(let transcript):
                let finalText = transcript.text.isEmpty ? self.livePartialText : transcript.text
                let cleaned = finalText.trimmingCharacters(in: .whitespacesAndNewlines)

                if cleaned.isEmpty {
                    self.showTransientPhase(.error(self.t("گفتاری تشخیص داده نشد", "No speech detected")), duration: 2.0)
                    return
                }

                let finalWords = transcript.words.isEmpty ? self.livePartialWords : transcript.words
                let langTag = transcript.lang.isEmpty ? self.speechLanguageMode.shortBadge : transcript.lang.uppercased()

                self.addHistoryItem(
                    text: cleaned,
                    words: finalWords,
                    duration: duration,
                    sourceLabel: self.t("میکروفون", "Microphone"),
                    detectedLang: langTag
                )

                let injected = TextInjector.inject(
                    text: cleaned,
                    appendSpace: self.appendTrailingSpace,
                    restoreClipboard: self.restoreClipboard
                )

                if injected {
                    let preview = cleaned.count > 48 ? String(cleaned.prefix(48)) + "…" : cleaned
                    self.showTransientPhase(.success(preview), duration: 1.6)
                } else {
                    self.showTransientPhase(
                        .error(self.t("متن کپی شد — مجوز Accessibility را فعال کنید", "Copied to clipboard — enable Accessibility")),
                        duration: 3.5
                    )
                }

            case .failure(let error):
                self.appendLog("Finalize error: \(error.localizedDescription)")
                self.showTransientPhase(.error(error.localizedDescription), duration: 4.0)
            }
        }
    }

    private func showTransientPhase(_ newPhase: DictationPhase, duration: TimeInterval) {
        hudDismissWorkItem?.cancel()
        phase = newPhase
        onStatusChanged?()
        onHUDUpdate?()

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if !self.phase.isBusy {
                self.phase = .idle
                self.onStatusChanged?()
                self.onHUDUpdate?()
            }
        }
        hudDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    // MARK: - Existing Audio File Transcription

    func pickAndTranscribeAudioFile() {
        let panel = NSOpenPanel()
        panel.title = t("انتخاب فایل صوتی برای تبدیل با TinyASR", "Choose Audio File to Transcribe")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav, .aiff]
        if panel.runModal() == .OK, let url = panel.url {
            transcribeAudioFile(at: url)
        }
    }

    func transcribeAudioFile(at url: URL) {
        fileTranscriptionError = nil
        fileTranscriptionResult = nil
        selectedAudioFileName = url.lastPathComponent

        guard isModelBundleReadyOnDisk else {
            fileTranscriptionError = t("ابتدا مدل en-fa.tzf را از تب موتور دانلود کنید (یا یک بار دکمه ضبط را بزنید).", "Please download en-fa.tzf first.")
            return
        }
        guard backendStatus.isAvailable else {
            fileTranscriptionError = t("کتابخانه نیتیو Rust TinyASR در باندل برنامه موجود نیست.", "Native Rust TinyASR library is not built.")
            return
        }

        isTranscribingFile = true
        idleUnloadTimer?.invalidate()

        let mode = speechLanguageMode
        let runDecodeAndASR = { [weak self] in
            guard let self = self else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let decoded = try AudioPipeline.decodeAudioFile(at: url)
                    self.engine.transcribePCM(samples: decoded.samples, mode: mode) { res in
                        self.isTranscribingFile = false
                        self.resetIdleUnloadTimer()
                        switch res {
                        case .success(let transcript):
                            self.fileTranscriptionResult = transcript
                            self.fileTranscriptionDuration = decoded.duration
                            if !transcript.text.isEmpty {
                                let langTag = transcript.lang.isEmpty ? mode.shortBadge : transcript.lang.uppercased()
                                self.addHistoryItem(
                                    text: transcript.text,
                                    words: transcript.words,
                                    duration: decoded.duration,
                                    sourceLabel: url.lastPathComponent,
                                    detectedLang: langTag
                                )
                            }
                        case .failure(let err):
                            self.fileTranscriptionError = err.localizedDescription
                            self.appendLog("File transcription failed: \(err.localizedDescription)")
                        }
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.isTranscribingFile = false
                        self.fileTranscriptionError = error.localizedDescription
                        self.resetIdleUnloadTimer()
                    }
                }
            }
        }

        if isModelLoadedInRAM {
            runDecodeAndASR()
        } else {
            isLoadingModel = true
            engine.loadModel(asrURL: enFaModelURL, vadURL: vadModelURL, paraURL: paraModelURL) { [weak self] res in
                guard let self = self else { return }
                self.isLoadingModel = false
                switch res {
                case .success:
                    self.isModelLoadedInRAM = true
                    runDecodeAndASR()
                case .failure(let err):
                    self.isTranscribingFile = false
                    self.fileTranscriptionError = err.localizedDescription
                }
            }
        }
    }

    func exportSRT(for result: TranscriptionResult) -> String {
        guard !result.words.isEmpty else {
            return "1\n00:00:00,000 --> 00:00:05,000\n\(result.text)\n"
        }
        var lines: [String] = []
        let chunkSize = 8
        var idx = 1
        var i = 0
        while i < result.words.count {
            let slice = Array(result.words[i..<min(i + chunkSize, result.words.count)])
            let start = formatSRTTime(slice.first?.start ?? 0)
            let end = formatSRTTime(slice.last?.end ?? 0)
            var phrase = ""
            for w in slice {
                if !phrase.isEmpty && !w.join { phrase += " " }
                phrase += w.word
            }
            lines.append("\(idx)\n\(start) --> \(end)\n\(phrase)\n")
            idx += 1
            i += chunkSize
        }
        return lines.joined(separator: "\n")
    }

    private func formatSRTTime(_ seconds: Double) -> String {
        let totalMs = max(0, Int((seconds * 1000.0).rounded()))
        let ms = totalMs % 1000
        let totalSec = totalMs / 1000
        let sec = totalSec % 60
        let min = (totalSec / 60) % 60
        let hr = totalSec / 3600
        return String(format: "%02d:%02d:%02d,%03d", hr, min, sec, ms)
    }

    // MARK: - Model Download, Cache, Load & Unload

    func downloadEnFaModel() {
        downloadError = nil
        downloader.downloadRequiredFiles(modelsDir: modelsDir, customEnFaURL: customModelURL)
    }

    func cancelModelDownload() {
        pendingRecordAfterDownload = false
        downloader.cancelDownload()
        downloadProgress = nil
        if case .downloadingModel = phase {
            phase = .idle
            onStatusChanged?()
            onHUDUpdate?()
        }
    }

    func loadModelIntoRAM() {
        guard isModelBundleReadyOnDisk, backendStatus.isAvailable, !isLoadingModel else { return }
        isLoadingModel = true
        engine.loadModel(asrURL: enFaModelURL, vadURL: vadModelURL, paraURL: paraModelURL) { [weak self] result in
            guard let self = self else { return }
            self.isLoadingModel = false
            switch result {
            case .success:
                self.isModelLoadedInRAM = true
                self.resetIdleUnloadTimer()
                self.appendLog("Loaded en-fa.tzf + silero_vad.onnx into RAM.")
            case .failure(let err):
                self.isModelLoadedInRAM = false
                self.downloadError = err.localizedDescription
                self.appendLog("Manual load failed: \(err.localizedDescription)")
            }
        }
    }

    func unloadModelFromRAM() {
        idleUnloadTimer?.invalidate()
        engine.unloadModel { [weak self] in
            self?.isModelLoadedInRAM = false
            self?.appendLog("Unloaded model from RAM.")
        }
    }

    func deleteCachedModel() {
        unloadModelFromRAM()
        try? FileManager.default.removeItem(at: enFaModelURL)
        try? FileManager.default.removeItem(at: vadModelURL)
        try? FileManager.default.removeItem(at: paraModelURL)
        refreshModelFileStatus()
        appendLog("Cleared cached TinyASR model files.")
    }

    func importLocalEnFaModel() {
        let panel = NSOpenPanel()
        panel.title = t("انتخاب فایل مدل en-fa.tzf", "Select en-fa.tzf Model File")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let srcURL = panel.url else { return }
        let name = srcURL.lastPathComponent.lowercased()
        let dest: URL
        if name == TinyASRModelSpec.asrFilename {
            dest = enFaModelURL
        } else if name == TinyASRModelSpec.vadFilename {
            dest = vadModelURL
        } else if name == TinyASRModelSpec.paraFilename {
            dest = paraModelURL
        } else {
            downloadError = t("فقط فایل‌های رسمی en-fa.tzf یا silero_vad.onnx مجاز هستند.", "Only official en-fa.tzf or silero_vad.onnx files are allowed.")
            return
        }

        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.copyItem(at: srcURL, to: dest)
            downloadError = nil
            refreshModelFileStatus()
            appendLog("Imported local file: \(dest.lastPathComponent)")
            if isModelBundleReadyOnDisk && backendStatus.isAvailable {
                loadModelIntoRAM()
            }
        } catch {
            downloadError = error.localizedDescription
        }
    }

    func openModelsFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([modelsDir])
    }

    private func resetIdleUnloadTimer() {
        idleUnloadTimer?.invalidate()
        idleUnloadTimer = nil
        let seconds = autoUnloadInterval.rawValue
        guard seconds > 0, isModelLoadedInRAM else { return }
        idleUnloadTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { [weak self] _ in
            guard let self = self, !self.phase.isBusy, !self.isTranscribingFile else { return }
            self.unloadModelFromRAM()
        }
    }

    // MARK: - Status & Permissions

    func refreshSystemStatus() {
        refreshPermissions()
        refreshModelFileStatus()
        backendStatus = engine.refreshBackend()
        isModelLoadedInRAM = engine.isModelLoaded
    }

    func refreshModelFileStatus() {
        let fm = FileManager.default
        if let size = fileSize(enFaModelURL), size > 5_000_000 {
            isASRModelDownloaded = true
            asrFileSizeBytes = size
        } else {
            isASRModelDownloaded = false
            asrFileSizeBytes = 0
        }

        if let size = fileSize(vadModelURL), size > 200_000 {
            isVADModelDownloaded = true
            vadFileSizeBytes = size
        } else {
            isVADModelDownloaded = false
            vadFileSizeBytes = 0
        }

        isParaModelDownloaded = fm.fileExists(atPath: paraModelURL.path)
    }

    private func fileSize(_ url: URL) -> Int64? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path),
              let attrs = try? fm.attributesOfItem(atPath: url.path),
              let sz = (attrs[.size] as? NSNumber)?.int64Value else {
            return nil
        }
        return sz
    }

    func refreshPermissions() {
        micAuthorized = (AudioPipeline.authorizationStatus() == .authorized)
        accessibilityTrusted = TextInjector.isAccessibilityTrusted(prompt: false)
        activeMicrophoneName = AudioPipeline.defaultMicrophoneName()
        if #available(macOS 13.0, *) {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    func requestMicrophonePermission() {
        if AudioPipeline.authorizationStatus() == .notDetermined {
            AudioPipeline.requestPermission { [weak self] _ in
                self?.refreshPermissions()
            }
        } else {
            openMicrophoneSettings()
        }
    }

    func openAccessibilitySettings() {
        _ = TextInjector.isAccessibilityTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    func openSoundInputSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            } catch {
                appendLog("Launch at login failed: \(error.localizedDescription)")
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            }
        }
    }

    // MARK: - History & Logs

    private func addHistoryItem(text: String, words: [WordTimestamp], duration: TimeInterval, sourceLabel: String, detectedLang: String) {
        let item = HistoryItem(
            id: UUID(),
            date: Date(),
            text: text,
            words: words,
            durationSeconds: duration,
            sourceLabel: sourceLabel,
            detectedLang: detectedLang
        )
        history.insert(item, at: 0)
        if history.count > 200 {
            history = Array(history.prefix(200))
        }
        saveHistory()
    }

    func deleteHistoryItem(_ item: HistoryItem) {
        history.removeAll(where: { $0.id == item.id })
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    func appendLog(_ message: String) {
        let formatter = ISO8601DateFormatter()
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: logFileURL.path),
               let handle = try? FileHandle(forWritingTo: logFileURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: logFileURL)
            }
        }
        DispatchQueue.main.async {
            self.reloadRecentLogs()
        }
    }

    func reloadRecentLogs() {
        guard let full = try? String(contentsOf: logFileURL, encoding: .utf8) else {
            recentLogs = ""
            return
        }
        let lines = full.components(separatedBy: .newlines).suffix(80)
        recentLogs = lines.joined(separator: "\n")
    }

    func openLogInFinder() {
        NSWorkspace.shared.open(logFileURL)
    }

    private func playSound(_ name: String) {
        guard playSounds else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }

    // MARK: - Persistence

    private func loadSettings() {
        let d = UserDefaults.standard
        if let raw = d.string(forKey: "uiLanguage"), let val = UILanguage(rawValue: raw) { uiLanguage = val }
        if let raw = d.string(forKey: "speechLanguageMode"), let val = SpeechLanguageMode(rawValue: raw) { speechLanguageMode = val }
        if let raw = d.string(forKey: "customModelURL") { customModelURL = raw }
        if d.object(forKey: "autoDownloadOnFirstRecord") != nil { autoDownloadOnFirstRecord = d.bool(forKey: "autoDownloadOnFirstRecord") }
        if let val = AutoUnloadInterval(rawValue: d.integer(forKey: "autoUnloadInterval")) { autoUnloadInterval = val }
        if let raw = d.string(forKey: "hotkeyPreset"), let val = HotkeyPreset(rawValue: raw) { hotkeyPreset = val }
        if let raw = d.string(forKey: "hudPosition"), let val = HUDPosition(rawValue: raw) { hudPosition = val }
        if d.object(forKey: "playSounds") != nil { playSounds = d.bool(forKey: "playSounds") }
        if d.object(forKey: "restoreClipboard") != nil { restoreClipboard = d.bool(forKey: "restoreClipboard") }
        if d.object(forKey: "appendTrailingSpace") != nil { appendTrailingSpace = d.bool(forKey: "appendTrailingSpace") }
    }

    private func saveSettings() {
        let d = UserDefaults.standard
        d.set(uiLanguage.rawValue, forKey: "uiLanguage")
        d.set(speechLanguageMode.rawValue, forKey: "speechLanguageMode")
        d.set(customModelURL, forKey: "customModelURL")
        d.set(autoDownloadOnFirstRecord, forKey: "autoDownloadOnFirstRecord")
        d.set(autoUnloadInterval.rawValue, forKey: "autoUnloadInterval")
        d.set(hotkeyPreset.rawValue, forKey: "hotkeyPreset")
        d.set(hudPosition.rawValue, forKey: "hudPosition")
        d.set(playSounds, forKey: "playSounds")
        d.set(restoreClipboard, forKey: "restoreClipboard")
        d.set(appendTrailingSpace, forKey: "appendTrailingSpace")
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyFileURL),
              let decoded = try? JSONDecoder().decode([HistoryItem].self, from: data) else { return }
        history = decoded
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: historyFileURL, options: .atomic)
        }
    }
}
