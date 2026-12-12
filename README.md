# TinyASR Dictate Pro for macOS

System-wide, 100% offline voice typing for **macOS (Apple Silicon)** powered natively by Telegram's [TinyASR](https://github.com/dkaraush/tinyasr) Rust engine (Zipformer2 + RNN-T/TDT + INT4 + Silero VAD + CPU SIMD) with the **en-fa.tzf** model (Persian, English & mixed speech).

تایپ صوتی سراسری و ۱۰۰٪ آفلاین در **تمامی برنامه‌های macOS** با موتور نیتیو Rust تلگرام (**TinyASR**) و مدل **en-fa.tzf** (پشتیبانی هم‌زمان از فارسی، انگلیسی و گفتار ترکیبی).

---

## Features / امکانات

- **Works in every macOS app:** Global hotkey (Option + Space or customizable) without stealing focus.
- **100% Offline & Private:** Native Apple Silicon Rust C-FFI (libtinyasr_bridge.dylib) with NEON SIMD.
- **Auto-download on first use:** Automatically downloads and caches en-fa.tzf (~30.1 MB) and silero_vad.onnx on first recording.
- **Real-time streaming HUD:** Live waveform, detected language badge (FA / EN), and live partial text.
- **Audio File Transcription:** Drag & drop WAV, MP3, M4A, FLAC, or CAF files with word-level timestamps and SRT export.
- **RAM Lifecycle Control:** Manual load/unload and automatic idle unload timer.
- **Bilingual UI:** Full Persian (RTL) and English (LTR) interface.

---

## Installation / نصب (macOS Apple Silicon)

1. Download the latest DMG from [Releases](https://github.com/singhaf9270/tinyasr-dictate-macos/releases).
2. Open the DMG and drag **TinyASR Dictate** into **Applications**.
3. Remove the macOS quarantine flag once in Terminal (ad-hoc signed build):

        xattr -cr "/Applications/TinyASR Dictate.app" && open "/Applications/TinyASR Dictate.app"

4. Enable **Microphone** and **Accessibility** permissions in System Settings > Privacy & Security.
5. Press Option + Space in any app; on first run it downloads en-fa.tzf automatically and starts recording.

---

## Build from Source / ساخت از سورس

Requirements: macOS 13+ (Apple Silicon), Xcode Command Line Tools, and Rust/Cargo.

    git clone https://github.com/singhaf9270/tinyasr-dictate-macos.git
    cd tinyasr-dictate-macos
    chmod +x build_dmg.sh build_dmg.command native/build_tinyasr_bridge.sh
    ./build_dmg.sh

---

## Credits & License

- Speech recognition engine & en-fa.tzf model by [dkaraush/tinyasr](https://github.com/dkaraush/tinyasr).
- Licensed under **GPL-3.0-or-later** (see LICENSE).
