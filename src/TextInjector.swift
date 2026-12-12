import Cocoa
import Carbon
import ApplicationServices

enum TextInjector {
    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [key: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    @discardableResult
    static func inject(text: String, appendSpace: Bool, restoreClipboard: Bool) -> Bool {
        let finalString = appendSpace ? (text + " ") : text
        let pasteboard = NSPasteboard.general
        let savedItems = restoreClipboard ? snapshotPasteboard(pasteboard) : []

        pasteboard.clearContents()
        pasteboard.setString(finalString, forType: .string)
        let injectedChangeCount = pasteboard.changeCount

        guard AXIsProcessTrusted() else {
            return false
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            sendCommandV()

            if restoreClipboard {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) {
                    if pasteboard.changeCount == injectedChangeCount {
                        restorePasteboard(pasteboard, items: savedItems)
                    }
                }
            }
        }
        return true
    }

    private static func sendCommandV() {
        let source = CGEventSource(stateID: .hidSystemState)
        let vKeyCode = CGKeyCode(kVK_ANSI_V)

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true)
        keyDown?.flags = .maskCommand

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private static func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        var snapshot: [[NSPasteboard.PasteboardType: Data]] = []
        for item in items {
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            if !dict.isEmpty {
                snapshot.append(dict)
            }
        }
        return snapshot
    }

    private static func restorePasteboard(_ pasteboard: NSPasteboard, items: [[NSPasteboard.PasteboardType: Data]]) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored: [NSPasteboardItem] = items.map { dict in
            let pbItem = NSPasteboardItem()
            for (type, data) in dict {
                pbItem.setData(data, forType: type)
            }
            return pbItem
        }
        pasteboard.writeObjects(restored)
    }
}
