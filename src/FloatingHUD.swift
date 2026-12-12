import Cocoa
import SwiftUI

struct FloatingHUDView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                switch state.phase {
                case .downloadingModel(let prog):
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(state.t("دانلود \(prog.currentFile) (\(prog.stepIndex)/\(prog.totalSteps))", "Downloading \(prog.currentFile) (\(prog.stepIndex)/\(prog.totalSteps))"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                            Spacer()
                            Text(prog.totalBytes > 0 ? "\(prog.formattedProgress) (\(prog.percentText))" : prog.sourceDescription)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.8))
                        }
                        ProgressView(value: prog.fraction, total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(Color(red: 0.35, green: 0.70, blue: 1.0))
                            .frame(width: 245)
                    }

                    Button(action: { state.cancelModelDownload() }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain)

                case .loadingModel:
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)

                    Text(state.t("بارگذاری en-fa.tzf در حافظه...", "Loading en-fa.tzf into memory..."))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white)

                case .recording:
                    Circle()
                        .fill(Color.red)
                        .frame(width: 10, height: 10)
                        .shadow(color: Color.red.opacity(0.85), radius: 5)

                    HStack(spacing: 3) {
                        ForEach(0..<state.liveWaveformBars.count, id: \.self) { idx in
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.30, green: 0.68, blue: 1.0), Color(red: 0.65, green: 0.38, blue: 1.0)],
                                        startPoint: .bottom,
                                        endPoint: .top
                                    )
                                )
                                .frame(width: 3, height: max(6, state.liveWaveformBars[idx] * 24))
                                .animation(.easeOut(duration: 0.08), value: state.liveWaveformBars[idx])
                        }
                    }
                    .frame(height: 26)

                    Text(formatDuration(state.recordingDuration))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.92))

                    Text(state.liveDetectedLang.isEmpty ? state.speechLanguageMode.shortBadge : state.liveDetectedLang)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.16))
                        .foregroundColor(.white)
                        .clipShape(Capsule())

                    Button(action: { state.stopRecordingAndFinalize() }) {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)

                    Button(action: { state.cancelRecording() }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)

                case .finalizing:
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)

                    Text(state.t("نهایی‌سازی و نقطه‌گذاری TinyASR...", "Finalizing TinyASR transcription..."))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white)

                case .success(let preview):
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.green)

                    Text(preview)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white)
                        .lineLimit(1)

                case .error(let msg):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(.orange)

                    Text(msg)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                        .lineLimit(2)

                case .idle:
                    EmptyView()
                }
            }

            if case .recording = state.phase, !state.livePartialText.isEmpty {
                Text(state.livePartialText)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(2)
                    .frame(maxWidth: 440, alignment: .leading)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .frame(minWidth: 280, maxWidth: 480)
        .background(
            ZStack {
                Color(red: 0.08, green: 0.09, blue: 0.12).opacity(0.94)
                LinearGradient(
                    colors: [Color.white.opacity(0.10), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.38), radius: 18, x: 0, y: 8)
        .padding(14)
        .environment(\.layoutDirection, state.uiLanguage == .fa ? .rightToLeft : .leftToRight)
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        let sec = Int(t)
        return String(format: "%02d:%02d", sec / 60, sec % 60)
    }
}

final class FloatingHUDController {
    private let panel: NSPanel
    private let hostingView: NSHostingView<FloatingHUDView>
    private let state: AppState

    init(state: AppState) {
        self.state = state
        self.hostingView = NSHostingView(rootView: FloatingHUDView(state: state))

        self.panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 86),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = hostingView
    }

    func syncVisibility() {
        if case .idle = state.phase {
            panel.orderOut(nil)
            return
        }

        let fitting = hostingView.fittingSize
        let width = max(320, min(520, fitting.width))
        let height = max(78, min(145, fitting.height))

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main

        if let screen = screen {
            let vf = screen.visibleFrame
            let x = vf.midX - width / 2
            let y: CGFloat
            switch state.hudPosition {
            case .bottom:
                y = vf.minY + 42
            case .top:
                y = vf.maxY - height - 18
            }
            panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }
        panel.orderFrontRegardless()
    }
}
