import Foundation

enum UILanguage: String, CaseIterable, Codable, Identifiable {
    case fa
    case en

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fa: return "فارسی"
        case .en: return "English"
        }
    }
}

enum SpeechLanguageMode: String, CaseIterable, Codable, Identifiable {
    case autoFaEn
    case persianOnly
    case englishOnly

    var id: String { rawValue }

    var langsCSV: String {
        switch self {
        case .autoFaEn: return "fa,en"
        case .persianOnly: return "fa"
        case .englishOnly: return "en"
        }
    }

    var startLang: String {
        switch self {
        case .autoFaEn: return "fa"
        case .persianOnly: return "fa"
        case .englishOnly: return "en"
        }
    }

    var shortBadge: String {
        switch self {
        case .autoFaEn: return "FA·EN"
        case .persianOnly: return "FA"
        case .englishOnly: return "EN"
        }
    }

    func title(_ ui: UILanguage) -> String {
        switch self {
        case .autoFaEn: return ui == .fa ? "🇮🇷🇬🇧 فارسی + انگلیسی (خودکار)" : "🇮🇷🇬🇧 Persian + English (Auto)"
        case .persianOnly: return ui == .fa ? "🇮🇷 فقط فارسی" : "🇮🇷 Persian Only"
        case .englishOnly: return ui == .fa ? "🇬🇧 فقط انگلیسی" : "🇬🇧 English Only"
        }
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case dashboard
    case transcribeFile
    case engineModel
    case history
    case settings

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "waveform.badge.mic"
        case .transcribeFile: return "doc.badge.plus"
        case .engineModel: return "cpu"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "slider.horizontal.3"
        }
    }

    func title(_ ui: UILanguage) -> String {
        switch self {
        case .dashboard: return ui == .fa ? "داشبورد" : "Dashboard"
        case .transcribeFile: return ui == .fa ? "تبدیل فایل صوتی" : "Audio File"
        case .engineModel: return ui == .fa ? "موتور و مدل en-fa" : "TinyASR & en-fa"
        case .history: return ui == .fa ? "تاریخچه" : "History"
        case .settings: return ui == .fa ? "تنظیمات" : "Settings"
        }
    }
}

enum HUDPosition: String, CaseIterable, Identifiable, Codable {
    case bottom
    case top

    var id: String { rawValue }

    func title(_ ui: UILanguage) -> String {
        switch self {
        case .bottom: return ui == .fa ? "پایین صفحه" : "Bottom Center"
        case .top: return ui == .fa ? "بالای صفحه" : "Top Center"
        }
    }
}

enum AutoUnloadInterval: Int, CaseIterable, Identifiable, Codable {
    case never = 0
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case thirtyMinutes = 1800

    var id: Int { rawValue }

    func title(_ ui: UILanguage) -> String {
        switch self {
        case .never: return ui == .fa ? "هرگز (همیشه آماده در رم)" : "Never (Keep loaded in RAM)"
        case .fiveMinutes: return ui == .fa ? "پس از ۵ دقیقه بیکاری" : "After 5 minutes idle"
        case .fifteenMinutes: return ui == .fa ? "پس از ۱۵ دقیقه بیکاری" : "After 15 minutes idle"
        case .thirtyMinutes: return ui == .fa ? "پس از ۳۰ دقیقه بیکاری" : "After 30 minutes idle"
        }
    }
}

enum HotkeyPreset: String, CaseIterable, Identifiable, Codable {
    case optionSpace
    case controlSpace
    case optionD
    case cmdShiftSpace
    case ctrlOptionSpace
    case f5

    var id: String { rawValue }

    var label: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space"
        case .optionD: return "⌥ D"
        case .cmdShiftSpace: return "⌘ ⇧ Space"
        case .ctrlOptionSpace: return "⌃ ⌥ Space"
        case .f5: return "F5"
        }
    }

    func description(_ ui: UILanguage) -> String {
        switch self {
        case .optionSpace: return ui == .fa ? "Option + Space (پیش‌فرض)" : "Option + Space (Default)"
        case .controlSpace: return ui == .fa ? "Control + Space" : "Control + Space"
        case .optionD: return ui == .fa ? "Option + D (بدون تداخل)" : "Option + D (Conflict-free)"
        case .cmdShiftSpace: return ui == .fa ? "Command + Shift + Space" : "Command + Shift + Space"
        case .ctrlOptionSpace: return ui == .fa ? "Control + Option + Space" : "Control + Option + Space"
        case .f5: return ui == .fa ? "کلید F5 (تک‌کلید)" : "F5 Key (Single key)"
        }
    }
}

struct TinyASRModelSpec {
    static let asrFilename = "en-fa.tzf"
    static let vadFilename = "silero_vad.onnx"
    static let paraFilename = "tinypar.tpar"
    static let displayName = "Telegram TinyASR (en-fa.tzf)"
    static let architecture = "Zipformer2 • RNN-T/TDT • INT4 • Silero VAD • CPU SIMD"
    static let supportedLanguagesFa = "فارسی، انگلیسی و گفتار ترکیبی فارسی-انگلیسی (مدل ۳۰ مگابایتی تلگرام)"
    static let supportedLanguagesEn = "Persian, English & Persian-English mixed speech (30.1 MB Telegram model)"
    static let licenseName = "GPL-3.0-or-later"
    static let officialBaseURL = "https://dkaraush.github.io/tinyasr/models/"
}

struct WordTimestamp: Identifiable, Codable, Equatable {
    var id: String { "\(start)-\(end)-\(word)" }
    let word: String
    let start: Double
    let end: Double
    let join: Bool

    init(word: String, start: Double, end: Double, join: Bool = false) {
        self.word = word
        self.start = start
        self.end = end
        self.join = join
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.word = (try? c.decode(String.self, forKey: .word)) ?? ""
        self.start = (try? c.decode(Double.self, forKey: .start)) ?? 0
        self.end = (try? c.decode(Double.self, forKey: .end)) ?? 0
        self.join = (try? c.decode(Bool.self, forKey: .join)) ?? false
    }

    var formattedRange: String {
        String(format: "%.2fs–%.2fs", start, end)
    }
}

struct TranscriptionResult: Codable, Equatable {
    let text: String
    let isFinal: Bool
    let lang: String
    let words: [WordTimestamp]

    enum CodingKeys: String, CodingKey {
        case text
        case isFinal = "is_final"
        case lang
        case words
    }

    init(text: String, isFinal: Bool, lang: String = "", words: [WordTimestamp] = []) {
        self.text = text
        self.isFinal = isFinal
        self.lang = lang
        self.words = words
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.text = (try? c.decode(String.self, forKey: .text)) ?? ""
        self.isFinal = (try? c.decode(Bool.self, forKey: .isFinal)) ?? false
        self.lang = (try? c.decode(String.self, forKey: .lang)) ?? ""
        self.words = (try? c.decode([WordTimestamp].self, forKey: .words)) ?? []
    }
}

struct DownloadProgressInfo: Equatable {
    var currentFile: String
    var stepIndex: Int
    var totalSteps: Int
    var fraction: Double
    var downloadedBytes: Int64
    var totalBytes: Int64
    var sourceDescription: String

    var formattedProgress: String {
        let dlMB = Double(downloadedBytes) / (1024.0 * 1024.0)
        if totalBytes > 0 {
            let totMB = Double(totalBytes) / (1024.0 * 1024.0)
            return String(format: "%.1f / %.1f MB", dlMB, totMB)
        }
        return String(format: "%.1f MB", dlMB)
    }

    var percentText: String {
        if totalBytes > 0 {
            return "\(Int((fraction * 100.0).rounded()))%"
        }
        return "..."
    }
}

struct HistoryItem: Identifiable, Codable, Equatable {
    let id: UUID
    let date: Date
    let text: String
    let words: [WordTimestamp]
    let durationSeconds: Double
    let sourceLabel: String
    let detectedLang: String
}

enum NativeBackendStatus: Equatable {
    case ffiReady(libraryPath: String, version: String)
    case notBuilt

    var isAvailable: Bool {
        if case .ffiReady = self { return true }
        return false
    }
}

enum DictationPhase: Equatable {
    case idle
    case downloadingModel(DownloadProgressInfo)
    case loadingModel
    case recording
    case finalizing
    case success(String)
    case error(String)

    var isBusy: Bool {
        switch self {
        case .downloadingModel, .loadingModel, .recording, .finalizing:
            return true
        default:
            return false
        }
    }
}
