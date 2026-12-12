import SwiftUI
import Cocoa
import UniformTypeIdentifiers

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blendingMode
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct MainWindowView: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(state: state)
                .frame(width: 230)

            Divider()

            ZStack {
                Color(NSColor.windowBackgroundColor)
                    .ignoresSafeArea()

                Group {
                    switch state.selectedTab {
                    case .dashboard:
                        DashboardTabView(state: state)
                    case .transcribeFile:
                        AudioFileTabView(state: state)
                    case .engineModel:
                        EngineAndModelTabView(state: state)
                    case .history:
                        HistoryTabView(state: state)
                    case .settings:
                        SettingsTabView(state: state)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 860, minHeight: 600)
        .environment(\.layoutDirection, state.uiLanguage == .fa ? .rightToLeft : .leftToRight)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.12, green: 0.48, blue: 0.98), Color(red: 0.42, green: 0.22, blue: 0.94)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 38, height: 38)
                        .shadow(color: Color.blue.opacity(0.30), radius: 6, y: 3)

                    Image(systemName: "waveform")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("TinyASR Dictate")
                        .font(.system(size: 14, weight: .bold))
                    Text("Telegram TinyASR • en-fa")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 26)
            .padding(.bottom, 18)

            VStack(spacing: 4) {
                ForEach(AppTab.allCases) { tab in
                    SidebarTabButton(
                        tab: tab,
                        isSelected: state.selectedTab == tab,
                        badgeCount: tab == .history ? state.history.count : nil,
                        alertDot: tab == .engineModel && (!state.backendStatus.isAvailable || !state.isModelBundleReadyOnDisk),
                        ui: state.uiLanguage
                    ) {
                        state.selectedTab = tab
                    }
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(statusText)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }

                HStack {
                    Text("en-fa.tzf • \(state.speechLanguageMode.shortBadge)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(state.hotkeyPreset.label)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
        }
        .background(VisualEffectBackground(material: .sidebar, blendingMode: .behindWindow))
    }

    private var statusColor: Color {
        switch state.phase {
        case .recording: return .red
        case .downloadingModel, .loadingModel, .finalizing: return .orange
        default:
            if state.micAuthorized && state.accessibilityTrusted && state.backendStatus.isAvailable && state.isModelBundleReadyOnDisk {
                return .green
            }
            return .orange
        }
    }

    private var statusText: String {
        switch state.phase {
        case .recording: return state.t("در حال استریم صدا...", "Streaming speech...")
        case .downloadingModel: return state.t("در حال دانلود en-fa.tzf...", "Downloading en-fa.tzf...")
        case .loadingModel: return state.t("بارگذاری در رم...", "Loading into RAM...")
        case .finalizing: return state.t("نهایی‌سازی...", "Finalizing...")
        default:
            if !state.backendStatus.isAvailable {
                return state.t("نیاز به بیلد Rust FFI", "Rust FFI not built")
            }
            if !state.isModelBundleReadyOnDisk {
                return state.t("دانلود خودکار با اولین ضبط", "Auto-download on record")
            }
            if !state.micAuthorized || !state.accessibilityTrusted {
                return state.t("نیاز به مجوز macOS", "Permissions needed")
            }
            return state.t("آماده در همه برنامه‌ها", "Ready everywhere")
        }
    }
}

struct SidebarTabButton: View {
    let tab: AppTab
    let isSelected: Bool
    let badgeCount: Int?
    let alertDot: Bool
    let ui: UILanguage
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(isSelected ? .white : .accentColor)
                    .frame(width: 20)

                Text(tab.title(ui))
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? .white : .primary)

                Spacer()

                if alertDot {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 7, height: 7)
                } else if let count = badgeCount, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                        .foregroundColor(isSelected ? .white : .secondary)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                Group {
                    if isSelected {
                        LinearGradient(
                            colors: [Color(red: 0.12, green: 0.48, blue: 0.98), Color(red: 0.36, green: 0.26, blue: 0.94)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    } else {
                        Color.clear
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 1. Dashboard Tab

struct DashboardTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(state.t("تایپ صوتی سراسری با Telegram TinyASR", "System-Wide Voice Typing — Telegram TinyASR"))
                            .font(.system(size: 21, weight: .bold))
                        Text(state.t("فقط موتور اصلی تلگرام (Rust + Apple Silicon SIMD) و مدل ۳۰ مگابایتی en-fa.tzf", "Dedicated Telegram TinyASR Rust engine + 30.1 MB en-fa.tzf model"))
                            .font(.system(size: 12.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()

                    Picker("", selection: $state.uiLanguage) {
                        ForEach(UILanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 130)
                }

                // Hero Action Card
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 18) {
                        Button(action: { state.toggleDictation() }) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: state.phase == .recording
                                                ? [Color.red, Color.orange]
                                                : [Color(red: 0.12, green: 0.48, blue: 0.98), Color(red: 0.44, green: 0.22, blue: 0.94)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 68, height: 68)
                                    .shadow(color: (state.phase == .recording ? Color.red : Color.blue).opacity(0.35), radius: 12, y: 4)

                                if case .downloadingModel = state.phase {
                                    ProgressView().colorScheme(.dark)
                                } else if case .loadingModel = state.phase {
                                    ProgressView().colorScheme(.dark)
                                } else if case .finalizing = state.phase {
                                    ProgressView().colorScheme(.dark)
                                } else {
                                    Image(systemName: state.phase == .recording ? "stop.fill" : "mic.fill")
                                        .font(.system(size: 26, weight: .semibold))
                                        .foregroundColor(.white)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(heroTitle)
                                    .font(.system(size: 15.5, weight: .bold))

                                Text(state.hotkeyPreset.label)
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.14))
                                    .foregroundColor(.accentColor)
                                    .clipShape(Capsule())
                            }

                            HStack(spacing: 10) {
                                Picker("", selection: $state.speechLanguageMode) {
                                    ForEach(SpeechLanguageMode.allCases) { m in
                                        Text(m.title(state.uiLanguage)).tag(m)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 225)

                                Label(
                                    state.isModelBundleReadyOnDisk
                                        ? state.t("دانلود شده (\(state.formattedTotalModelSize))", "Cached (\(state.formattedTotalModelSize))")
                                        : state.t("دانلود خودکار با اولین ضبط", "Auto-downloads on 1st record"),
                                    systemImage: state.isModelBundleReadyOnDisk ? "checkmark.circle.fill" : "arrow.down.circle"
                                )
                                .font(.system(size: 11.5, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background((state.isModelBundleReadyOnDisk ? Color.green : Color.blue).opacity(0.12))
                                .foregroundColor(state.isModelBundleReadyOnDisk ? .green : .blue)
                                .clipShape(Capsule())
                            }
                        }
                        Spacer()
                    }

                    if let prog = state.downloadProgress {
                        VStack(alignment: .leading, spacing: 5) {
                            ProgressView(value: prog.fraction, total: 1.0)
                                .progressViewStyle(.linear)
                            HStack {
                                Text(state.t("دانلود \(prog.currentFile) (\(prog.stepIndex)/\(prog.totalSteps)) از \(prog.sourceDescription)...", "Downloading \(prog.currentFile) (\(prog.stepIndex)/\(prog.totalSteps))..."))
                                    .font(.system(size: 11.5))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text("\(prog.formattedProgress) (\(prog.percentText))")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.accentColor)
                                Button(state.t("لغو", "Cancel")) { state.cancelModelDownload() }
                                    .buttonStyle(.bordered).controlSize(.mini)
                            }
                        }
                    }

                    if case .recording = state.phase {
                        HStack(spacing: 10) {
                            Image(systemName: "waveform")
                                .foregroundColor(.accentColor)
                            Text(state.livePartialText.isEmpty
                                 ? state.t("در حال گوش دادن زنده (استریم لحظه‌ای Zipformer2)...", "Listening live (Zipformer2 streaming)...")
                                 : state.livePartialText)
                                .font(.system(size: 13.5))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(10)
                        .background(Color.accentColor.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                }
                .padding(18)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(cardBorder)

                // Readiness Checklist
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(state.t("وضعیت سیستم و موتور نیتیو TinyASR", "System & Native TinyASR Status"), systemImage: "checkmark.shield.fill")
                            .font(.system(size: 14, weight: .bold))
                        Spacer()
                        Button(action: { state.refreshSystemStatus() }) {
                            Label(state.t("بروزرسانی", "Refresh"), systemImage: "arrow.clockwise")
                                .font(.system(size: 11.5))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    ReadinessRow(
                        title: state.t("مجوز میکروفون", "Microphone Permission"),
                        subtitle: state.micAuthorized
                            ? state.t("فعال — ورودی: \(state.activeMicrophoneName)", "Granted — Input: \(state.activeMicrophoneName)")
                            : state.t("برای ضبط زنده 16kHz PCM الزامی است", "Required for live 16kHz PCM capture"),
                        isReady: state.micAuthorized,
                        actionTitle: state.micAuthorized ? state.t("تنظیمات صدا", "Sound") : state.t("فعال‌سازی", "Enable"),
                        action: {
                            if state.micAuthorized { state.openSoundInputSettings() }
                            else { state.requestMicrophonePermission() }
                        }
                    )

                    Divider()

                    ReadinessRow(
                        title: state.t("مجوز Accessibility (تایپ در همه برنامه‌ها)", "Accessibility (Type in All Apps)"),
                        subtitle: state.accessibilityTrusted
                            ? state.t("فعال — تایپ خودکار در تمام برنامه‌های مک آماده است", "Granted — System-wide auto-typing enabled")
                            : state.t("تیک TinyASR Dictate را در تنظیمات Accessibility روشن کنید", "Enable TinyASR Dictate in Privacy > Accessibility"),
                        isReady: state.accessibilityTrusted,
                        actionTitle: state.t("باز کردن تنظیمات", "Open Settings"),
                        action: { state.openAccessibilitySettings() }
                    )

                    Divider()

                    ReadinessRow(
                        title: state.t("موتور نیتیو Rust TinyASR (Apple Silicon SIMD)", "Native Rust TinyASR Engine (Apple Silicon SIMD)"),
                        subtitle: nativeEngineSubtitle,
                        isReady: state.backendStatus.isAvailable,
                        actionTitle: state.t("جزئیات موتور", "Engine Details"),
                        action: { state.selectedTab = .engineModel }
                    )

                    Divider()

                    ReadinessRow(
                        title: state.t("مدل رسمی en-fa.tzf + Silero VAD", "Official en-fa.tzf + Silero VAD"),
                        subtitle: state.isModelBundleReadyOnDisk
                            ? state.t("دانلود شده (\(state.formattedTotalModelSize)) • رم: \(state.isModelLoadedInRAM ? "بارگذاری‌شده ✓" : "آماده بارگذاری خودکار")", "Downloaded (\(state.formattedTotalModelSize)) • RAM: \(state.isModelLoadedInRAM ? "Loaded ✓" : "Auto-loads")")
                            : state.t("دانلود نشده — به محض زدن دکمه ضبط به‌صورت خودکار دانلود (~۳۲ مگابایت) و ذخیره می‌شود", "Not downloaded — auto-downloads (~32 MB) on first record"),
                        isReady: state.isModelBundleReadyOnDisk,
                        actionTitle: state.isModelBundleReadyOnDisk ? state.t("مدیریت", "Manage") : state.t("دانلود الان", "Download Now"),
                        action: {
                            if state.isModelBundleReadyOnDisk { state.selectedTab = .engineModel }
                            else { state.downloadEnFaModel() }
                        }
                    )
                }
                .padding(16)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(cardBorder)

                // Live Test Scratchpad
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(state.t("کادر تست فوری تایپ صوتی (فارسی و انگلیسی)", "Live Dictation Test Pad (Persian & English)"), systemImage: "text.cursor")
                            .font(.system(size: 14, weight: .bold))
                        Spacer()
                        if !state.scratchpadText.isEmpty {
                            Button(state.t("کپی", "Copy")) { state.copyToClipboard(state.scratchpadText) }
                                .buttonStyle(.bordered).controlSize(.small)
                            Button(state.t("پاک کردن", "Clear")) { state.scratchpadText = "" }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                    }

                    Text(state.t("داخل کادر کلیک کنید و کلید \(state.hotkeyPreset.label) را بزنید (در اولین بار، فایل en-fa.tzf خودکار دانلود شده و بلافاصله ضبط شروع می‌شود):", "Click inside and press \(state.hotkeyPreset.label) (first press auto-downloads en-fa.tzf and starts recording):"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    TextEditor(text: $state.scratchpadText)
                        .font(.system(size: 14))
                        .frame(minHeight: 105)
                        .padding(8)
                        .background(Color(NSColor.textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                }
                .padding(16)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(cardBorder)
            }
            .padding(24)
        }
    }

    private var heroTitle: String {
        switch state.phase {
        case .downloadingModel(let p): return state.t("در حال دانلود خودکار \(p.currentFile)...", "Auto-downloading \(p.currentFile)...")
        case .loadingModel: return state.t("در حال بارگذاری مدل در حافظه...", "Loading en-fa.tzf into memory...")
        case .recording: return state.t("در حال گوش دادن زنده... (دوباره بزنید تا تایپ شود)", "Streaming live... (Press again to finalize)")
        case .finalizing: return state.t("در حال نهایی‌سازی و نقطه‌گذاری...", "Finalizing punctuation & timestamps...")
        case .success: return state.t("با موفقیت تایپ شد!", "Typed successfully!")
        case .error(let m): return m
        case .idle:
            if !state.isModelBundleReadyOnDisk {
                return state.t("برای دانلود خودکار en-fa.tzf و شروع ضبط بزنید", "Press to auto-download en-fa.tzf & start")
            }
            return state.t("آماده برای تایپ صوتی آفلاین", "Ready for Offline Voice Typing")
        }
    }

    private var nativeEngineSubtitle: String {
        switch state.backendStatus {
        case .ffiReady(_, let ver):
            return state.t("متصل به کتابخانه نیتیو Rust C-FFI (نسخه \(ver)) — استریم لحظه‌ای + Silero VAD + تایم‌استمپ فعال", "Connected to Native Rust C-FFI (v\(ver)) — Live streaming + Silero VAD + Timestamps active")
        case .notBuilt:
            return state.t("کتابخانه libtinyasr_bridge.dylib در باندل برنامه پیدا نشد", "libtinyasr_bridge.dylib was not found in the app bundle")
        }
    }
}

struct ReadinessRow: View {
    let title: String
    let subtitle: String
    let isReady: Bool
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isReady ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 20))
                .foregroundColor(isReady ? .green : .orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Button(actionTitle, action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}

// MARK: - 2. Audio File Transcription Tab

struct AudioFileTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(state.t("تبدیل فایل صوتی به متن (آفلاین با en-fa.tzf)", "Transcribe Audio File (Offline with en-fa.tzf)"))
                            .font(.system(size: 21, weight: .bold))
                        Text(state.t("فایل‌های صوتی (WAV, MP3, M4A, FLAC, CAF) را با نقطه‌گذاری خودکار و تایم‌استمپ سطح کلمه تبدیل کنید.", "Convert WAV, MP3, M4A, FLAC or CAF files with automatic punctuation and word-level timestamps."))
                            .font(.system(size: 12.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $state.speechLanguageMode) {
                        ForEach(SpeechLanguageMode.allCases) { m in
                            Text(m.title(state.uiLanguage)).tag(m)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }

                VStack(spacing: 12) {
                    Image(systemName: state.isTranscribingFile ? "waveform.circle.fill" : "arrow.up.doc.fill")
                        .font(.system(size: 36))
                        .foregroundColor(state.isFileDropTargeted ? .accentColor : .secondary)

                    if state.isTranscribingFile {
                        ProgressView()
                        Text(state.t("در حال پردازش فایل \(state.selectedAudioFileName) با TinyASR...", "Transcribing \(state.selectedAudioFileName) with TinyASR..."))
                            .font(.system(size: 13.5, weight: .medium))
                    } else {
                        Text(state.t("فایل صوتی را اینجا بکشید و رها کنید", "Drag & drop an audio file here"))
                            .font(.system(size: 14, weight: .semibold))

                        Button(action: { state.pickAndTranscribeAudioFile() }) {
                            Label(state.t("انتخاب فایل صوتی از مک", "Choose Audio File"), systemImage: "folder")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 34)
                .background(state.isFileDropTargeted ? Color.accentColor.opacity(0.09) : cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            state.isFileDropTargeted ? Color.accentColor : Color.primary.opacity(0.14),
                            style: StrokeStyle(lineWidth: state.isFileDropTargeted ? 2 : 1, dash: [6, 4])
                        )
                )
                .onDrop(of: [.fileURL], isTargeted: $state.isFileDropTargeted) { providers in
                    guard let provider = providers.first else { return false }
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        if let url = url {
                            DispatchQueue.main.async {
                                state.transcribeAudioFile(at: url)
                            }
                        }
                    }
                    return true
                }

                if let err = state.fileTranscriptionError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
                        Text(err).font(.system(size: 12.5))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                if let result = state.fileTranscriptionResult {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Label(state.selectedAudioFileName, systemImage: "doc.text.fill")
                                .font(.system(size: 14, weight: .bold))
                            Text(String(format: "• %.1fs", state.fileTranscriptionDuration))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            Spacer()

                            Button(state.t("کپی متن", "Copy Text")) { state.copyToClipboard(result.text) }
                                .buttonStyle(.bordered).controlSize(.small)
                            Button(state.t("کپی زیرنویس SRT", "Copy SRT")) { state.copyToClipboard(state.exportSRT(for: result)) }
                                .buttonStyle(.bordered).controlSize(.small)
                        }

                        Text(result.text)
                            .font(.system(size: 14))
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(NSColor.textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 10))

                        if !result.words.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(state.t("تایم‌استمپ سطح کلمه (Word-Level Timestamps):", "Word-Level Timestamps:"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(.secondary)

                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 125), spacing: 8)], alignment: .leading, spacing: 8) {
                                    ForEach(result.words) { w in
                                        HStack(spacing: 5) {
                                            Text(w.word).font(.system(size: 12, weight: .medium))
                                            Spacer(minLength: 2)
                                            Text(w.formattedRange).font(.system(size: 9.5, design: .monospaced)).foregroundColor(.secondary)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(Color.primary.opacity(0.05))
                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(cardBorder)
                }
            }
            .padding(24)
        }
    }
}

// MARK: - 3. Exclusive Telegram TinyASR Engine & en-fa.tzf Model Tab

struct EngineAndModelTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.t("موتور اختصاصی Telegram TinyASR و مدل en-fa.tzf", "Dedicated Telegram TinyASR Engine & en-fa.tzf"))
                        .font(.system(size: 21, weight: .bold))
                    Text(TinyASRModelSpec.architecture)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                // Dedicated en-fa.tzf + silero_vad.onnx Card
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(state.isModelBundleReadyOnDisk ? Color.green.opacity(0.14) : Color.blue.opacity(0.12))
                                .frame(width: 48, height: 48)
                            Image(systemName: state.isModelBundleReadyOnDisk ? "checkmark.seal.fill" : "arrow.down.doc.fill")
                                .font(.system(size: 22))
                                .foregroundColor(state.isModelBundleReadyOnDisk ? .green : .blue)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text("en-fa.tzf")
                                    .font(.system(size: 16, weight: .bold, design: .monospaced))

                                if state.isModelBundleReadyOnDisk {
                                    Label(state.t("دانلود شده (\(state.formattedTotalModelSize))", "Downloaded (\(state.formattedTotalModelSize))"), systemImage: "checkmark")
                                        .font(.system(size: 11, weight: .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.green.opacity(0.15))
                                        .foregroundColor(.green)
                                        .clipShape(Capsule())
                                } else {
                                    Text(state.t("دانلود نشده", "Not Downloaded"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.orange.opacity(0.16))
                                        .foregroundColor(.orange)
                                        .clipShape(Capsule())
                                }

                                if state.isModelLoadedInRAM {
                                    Label(state.t("در حافظه (RAM)", "Loaded in RAM"), systemImage: "memorychip")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.purple.opacity(0.14))
                                        .foregroundColor(.purple)
                                        .clipShape(Capsule())
                                }
                            }

                            Text(state.uiLanguage == .fa ? TinyASRModelSpec.supportedLanguagesFa : TinyASRModelSpec.supportedLanguagesEn)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        if state.downloadProgress != nil {
                            Button(state.t("لغو دانلود", "Cancel")) { state.cancelModelDownload() }
                                .buttonStyle(.bordered)
                        } else if state.isModelBundleReadyOnDisk {
                            HStack(spacing: 8) {
                                if state.isModelLoadedInRAM {
                                    Button(state.t("تخلیه از رم", "Unload RAM")) { state.unloadModelFromRAM() }
                                        .buttonStyle(.bordered).controlSize(.small)
                                } else {
                                    Button(action: { state.loadModelIntoRAM() }) {
                                        if state.isLoadingModel {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Text(state.t("بارگذاری در رم", "Load in RAM"))
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .disabled(!state.backendStatus.isAvailable || state.isLoadingModel)
                                }

                                Button(action: { state.deleteCachedModel() }) {
                                    Image(systemName: "trash").foregroundColor(.red)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        } else {
                            Button(action: { state.downloadEnFaModel() }) {
                                Label(state.t("دانلود en-fa.tzf", "Download en-fa.tzf"), systemImage: "arrow.down.circle.fill")
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    // Individual file cache badges
                    HStack(spacing: 10) {
                        FileCachePill(
                            name: "en-fa.tzf",
                            downloaded: state.isASRModelDownloaded,
                            detail: state.isASRModelDownloaded ? String(format: "%.1f MB", Double(state.asrFileSizeBytes) / 1048576.0) : "30.1 MB"
                        )
                        FileCachePill(
                            name: "silero_vad.onnx",
                            downloaded: state.isVADModelDownloaded,
                            detail: state.isVADModelDownloaded ? String(format: "%.1f MB", Double(state.vadFileSizeBytes) / 1048576.0) : "~1.8 MB"
                        )
                        FileCachePill(
                            name: "tinypar.tpar (اختیاری)",
                            downloaded: state.isParaModelDownloaded,
                            detail: state.isParaModelDownloaded ? "OK" : "Optional"
                        )
                    }

                    if let prog = state.downloadProgress {
                        VStack(alignment: .leading, spacing: 5) {
                            ProgressView(value: prog.fraction, total: 1.0)
                                .progressViewStyle(.linear)
                            HStack {
                                Text("\(prog.currentFile) (\(prog.stepIndex)/\(prog.totalSteps)) — \(prog.sourceDescription)")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text("\(prog.formattedProgress) (\(prog.percentText))")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }

                    if let err = state.downloadError {
                        Text("⚠️ \(err)")
                            .font(.system(size: 12))
                            .foregroundColor(.red)
                    }

                    Divider()

                    Toggle(
                        state.t("دانلود خودکار en-fa.tzf در اولین بار زدن دکمه ضبط", "Automatically download en-fa.tzf on first record press"),
                        isOn: $state.autoDownloadOnFirstRecord
                    )

                    HStack {
                        Text(state.t("تخلیه خودکار مدل از رم:", "Auto-unload from RAM:"))
                            .font(.system(size: 12.5))
                        Spacer()
                        Picker("", selection: $state.autoUnloadInterval) {
                            ForEach(AutoUnloadInterval.allCases) { interval in
                                Text(interval.title(state.uiLanguage)).tag(interval)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 230)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text(state.t("لینک مستقیم اختیاری (در حالت پیش‌فرض خودکار از dkaraush.github.io/tinyasr/models/ دانلود می‌شود):", "Optional direct en-fa.tzf URL (defaults to official dkaraush.github.io/tinyasr/models/):"))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)

                        HStack(spacing: 8) {
                            TextField("https://dkaraush.github.io/tinyasr/models/en-fa.tzf.gz", text: $state.customModelURL)
                                .textFieldStyle(.roundedBorder)
                                .environment(\.layoutDirection, .leftToRight)

                            Button(action: { state.importLocalEnFaModel() }) {
                                Label(state.t("وارد کردن فایل دستی", "Import File"), systemImage: "folder.badge.plus")
                            }
                            .buttonStyle(.bordered)

                            Button(action: { state.openModelsFolder() }) {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(16)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(cardBorder)

                // Native Rust FFI Engine Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(state.t("وضعیت کتابخانه نیتیو Rust FFI (dkaraush/tinyasr)", "Native Rust FFI Engine (dkaraush/tinyasr)"), systemImage: "cpu.fill")
                            .font(.system(size: 14, weight: .bold))
                        Spacer()
                        Button(state.t("بررسی مجدد", "Re-check")) { state.refreshSystemStatus() }
                            .buttonStyle(.bordered).controlSize(.small)
                    }

                    switch state.backendStatus {
                    case .ffiReady(let path, let ver):
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(.green).font(.system(size: 20))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.t("فعال و آماده — استریم زنده + Silero VAD + نقطه‌گذاری خودکار + تایم‌استمپ کلمات (نسخه \(ver))", "Active — Live Streaming + Silero VAD + Punctuation + Word Timestamps (v\(ver))"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(path)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }

                    case .notBuilt:
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                            Text(state.t("کتابخانه libtinyasr_bridge.dylib در باندل برنامه پیدا نشد.", "libtinyasr_bridge.dylib was not found in the app bundle."))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                    }

                    HStack(spacing: 8) {
                        FeatureBadge(text: "Zipformer2")
                        FeatureBadge(text: "RNN-T / TDT")
                        FeatureBadge(text: "INT4")
                        FeatureBadge(text: "Silero VAD")
                        FeatureBadge(text: "Apple Silicon SIMD")
                        FeatureBadge(text: "100% Offline")
                    }
                }
                .padding(16)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(cardBorder)

                VStack(alignment: .leading, spacing: 6) {
                    Label("License: GPL-3.0-or-later", systemImage: "doc.plaintext")
                        .font(.system(size: 13, weight: .bold))
                    Text(state.t(
                        "موتور TinyASR (github.com/dkaraush/tinyasr) و فایل مدل en-fa.tzf تحت مجوز GPL-3.0-or-later منتشر شده‌اند.",
                        "TinyASR (github.com/dkaraush/tinyasr) and en-fa.tzf are licensed under GPL-3.0-or-later."
                    ))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(cardBorder)
            }
            .padding(24)
        }
    }
}

struct FileCachePill: View {
    let name: String
    let downloaded: Bool
    let detail: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: downloaded ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundColor(downloaded ? .green : .secondary)
                .font(.system(size: 11))
            Text(name)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
            Text("(\(detail))")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background((downloaded ? Color.green : Color.secondary).opacity(0.09))
        .clipShape(Capsule())
    }
}

struct FeatureBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.06))
            .clipShape(Capsule())
    }
}

// MARK: - 4. History Tab

struct HistoryTabView: View {
    @ObservedObject var state: AppState

    private var filtered: [HistoryItem] {
        let q = state.historySearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return state.history }
        return state.history.filter { $0.text.lowercased().contains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.t("تاریخچه تبدیل‌های TinyASR", "TinyASR Transcription History"))
                        .font(.system(size: 21, weight: .bold))
                    Text(state.t("تمام متن‌های میکروفون و فایل‌های صوتی همراه با تایم‌استمپ کلمات اینجا ذخیره می‌شوند.", "All microphone dictations and audio file transcriptions are archived here."))
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                if !state.history.isEmpty {
                    Button(role: .destructive, action: { state.clearHistory() }) {
                        Label(state.t("پاک کردن همه", "Clear All"), systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            TextField(state.t("جستجو در تاریخچه...", "Search history..."), text: $state.historySearchText)
                .textFieldStyle(.roundedBorder)

            if filtered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 38))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text(state.t("هنوز موردی ثبت نشده است", "No transcriptions yet"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Text(item.sourceLabel)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(Color.accentColor.opacity(0.12))
                                        .foregroundColor(.accentColor)
                                        .clipShape(Capsule())

                                    if !item.detectedLang.isEmpty {
                                        Text(item.detectedLang)
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.purple.opacity(0.12))
                                            .foregroundColor(.purple)
                                            .clipShape(Capsule())
                                    }

                                    Text(String(format: "• %.1fs", item.durationSeconds))
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)

                                    Spacer()

                                    Text(formatDate(item.date))
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)

                                    if !item.words.isEmpty {
                                        Button(action: {
                                            state.expandedHistoryID = (state.expandedHistoryID == item.id) ? nil : item.id
                                        }) {
                                            Image(systemName: "clock")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }

                                    Button(action: { state.copyToClipboard(item.text) }) {
                                        Image(systemName: "doc.on.doc")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button(action: { state.deleteHistoryItem(item) }) {
                                        Image(systemName: "trash").foregroundColor(.red)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }

                                Text(item.text)
                                    .font(.system(size: 13.5))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                if state.expandedHistoryID == item.id && !item.words.isEmpty {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 6)], alignment: .leading, spacing: 6) {
                                        ForEach(item.words) { w in
                                            HStack(spacing: 4) {
                                                Text(w.word).font(.system(size: 11))
                                                Spacer(minLength: 2)
                                                Text(w.formattedRange).font(.system(size: 9, design: .monospaced)).foregroundColor(.secondary)
                                            }
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(Color.primary.opacity(0.05))
                                            .clipShape(RoundedRectangle(cornerRadius: 5))
                                        }
                                    }
                                    .padding(.top, 4)
                                }
                            }
                            .padding(13)
                            .background(cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(cardBorder)
                        }
                    }
                }
            }
        }
        .padding(24)
    }

    private func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: date)
    }
}

// MARK: - 5. Settings Tab

struct SettingsTabView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(state.t("تنظیمات و میانبرها", "Settings & Shortcuts"))
                    .font(.system(size: 21, weight: .bold))

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(state.t("کلید میانبر سراسری (در همه برنامه‌ها)", "Global Hotkey (Works Everywhere)"), systemImage: "command")
                            .font(.system(size: 14, weight: .bold))
                        Spacer()
                        Label(
                            state.hotkeyRegistered ? state.t("ثبت شد", "Active") : state.t("تداخل کلید", "Conflict"),
                            systemImage: state.hotkeyRegistered ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(state.hotkeyRegistered ? .green : .orange)
                    }

                    Picker(state.t("انتخاب شورتکات:", "Select Hotkey:"), selection: $state.hotkeyPreset) {
                        ForEach(HotkeyPreset.allCases) { preset in
                            Text(preset.description(state.uiLanguage)).tag(preset)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 320)
                }
                .padding(16)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(cardBorder)

                VStack(alignment: .leading, spacing: 12) {
                    Label(state.t("رفتار تایپ و ظاهر", "Typing Behavior & Appearance"), systemImage: "sparkles")
                        .font(.system(size: 14, weight: .bold))

                    HStack {
                        Text(state.t("محل نمایش نوار شناور (HUD):", "Floating HUD Position:"))
                            .font(.system(size: 13))
                        Spacer()
                        Picker("", selection: $state.hudPosition) {
                            ForEach(HUDPosition.allCases) { pos in
                                Text(pos.title(state.uiLanguage)).tag(pos)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                    }

                    Divider()

                    Toggle(state.t("اضافه کردن فاصله (Space) بعد از هر جمله", "Append trailing space after dictated text"), isOn: $state.appendTrailingSpace)
                    Toggle(state.t("بازگردانی خودکار محتوای قبلی کلیپ‌بورد پس از تایپ", "Automatically restore previous clipboard after pasting"), isOn: $state.restoreClipboard)
                    Toggle(state.t("پخش افکت صوتی هنگام شروع و پایان ضبط", "Play audio cues on start & stop"), isOn: $state.playSounds)

                    if #available(macOS 13.0, *) {
                        Toggle(
                            state.t("اجرای خودکار هنگام روشن شدن مک (Launch at Login)", "Launch automatically at login"),
                            isOn: Binding(
                                get: { state.launchAtLogin },
                                set: { state.setLaunchAtLogin($0) }
                            )
                        )
                    }
                }
                .padding(16)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(cardBorder)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(state.t("لاگ سیستم و عیب‌یابی", "System Logs & Diagnostics"), systemImage: "doc.text.magnifyingglass")
                            .font(.system(size: 14, weight: .bold))
                        Spacer()
                        Button(state.t("بروزرسانی", "Refresh")) { state.reloadRecentLogs() }
                            .buttonStyle(.bordered).controlSize(.small)
                        Button(state.t("باز کردن فایل لاگ", "Open Log File")) { state.openLogInFinder() }
                            .buttonStyle(.bordered).controlSize(.small)
                    }

                    ScrollView {
                        Text(state.recentLogs.isEmpty ? state.t("هنوز لاگی ثبت نشده است.", "No logs recorded yet.") : state.recentLogs)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 110)
                    .padding(10)
                    .background(Color(NSColor.textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.1), lineWidth: 1))
                }
                .padding(16)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(cardBorder)
            }
            .padding(24)
        }
        .onAppear { state.reloadRecentLogs() }
    }
}

private var cardBackground: Color {
    Color(NSColor.controlBackgroundColor)
}

private var cardBorder: some View {
    RoundedRectangle(cornerRadius: 14, style: .continuous)
        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
}
