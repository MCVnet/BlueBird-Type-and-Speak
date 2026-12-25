import AppKit
import Carbon

enum AccessibilityAccess {
    // This is the documented CFString option. The SDK imports the underlying C global as mutable.
    private static let promptKey = "AXTrustedCheckOptionPrompt"

    static func prepare() {
        _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    }

    static func allows(_ bundle: String?, prompt: Bool = false) -> Bool {
        if #available(macOS 27.3, *), let bundle {
            let key = kAXTrustedCheckOptionTargetBundleIdentifier as String
            return AXIsProcessTrustedWithOptions([key: bundle, promptKey: prompt] as CFDictionary)
        }
        return AXIsProcessTrustedWithOptions([promptKey: prompt] as CFDictionary)
    }
}

@MainActor
struct SelectionSnapshot {
    let pid: pid_t
    let app: String
    let bundle: String?
    let window: AXUIElement
    let field: AXUIElement
    let range: CFRange?
    let value: String?
    let selected: String
    let richText: NSAttributedString?
    let editable: Bool

    static func capture() async throws -> Self {
        guard !IsSecureEventInputEnabled() else { throw ActionError.protected }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { throw ActionError.selection }
        guard AccessibilityAccess.allows(app.bundleIdentifier, prompt: true) else { throw ActionError.permission }
        let pid = app.processIdentifier
        let (window, field) = try focused(pid)
        let range = selectedRange(field)
        let value: String? = attribute(field, kAXValueAttribute)
        var selected: String? = attribute(field, kAXSelectedTextAttribute)
        if selected?.isEmpty != false, let range, let value {
            let text = value as NSString
            if range.location >= 0, range.length > 0, range.location <= text.length,
               range.length <= text.length - range.location {
                selected = text.substring(with: NSRange(location: range.location, length: range.length))
            }
        }

        var richText: NSAttributedString?
        if let range, range.length > 0 {
            var parameter = range
            if let axRange = AXValueCreate(.cfRange, &parameter) {
                var response: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(field,
                    kAXAttributedStringForRangeParameterizedAttribute as CFString, axRange, &response) == .success {
                    richText = response as? NSAttributedString
                }
            }
        }
        if selected?.isEmpty != false {
            guard isFront(pid), let live = try? focused(pid), CFEqual(live.0, window), CFEqual(live.1, field) else {
                throw ActionError.target
            }
            let copied = try await Clipboard.copy(pid)
            selected = copied.text
            if richText == nil { richText = copied.rich }
            guard isFront(pid), let current = try? focused(pid), CFEqual(current.0, window), CFEqual(current.1, field),
                  let currentRange = selectedRange(current.1),
                  range.map({ sameRange($0, currentRange) }) ?? true,
                  value == (attribute(current.1, kAXValueAttribute) as String?) else {
                // Some read-only views expose text solely through Copy. They can still show a result.
                guard !isEditable(field), isFront(pid), let same = try? focused(pid),
                      CFEqual(same.0, window), CFEqual(same.1, field) else { throw ActionError.target }
                return try snapshot(pid, app, window, field, nil, nil, selected, richText)
            }
        }
        return try snapshot(pid, app, window, field, range, value, selected, richText)
    }

    private static func snapshot(_ pid: pid_t, _ app: NSRunningApplication, _ window: AXUIElement,
                                 _ field: AXUIElement, _ range: CFRange?, _ value: String?, _ selected: String?,
                                 _ richText: NSAttributedString?) throws -> Self {
        guard let selected, !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ActionError.selection
        }
        return .init(pid: pid, app: app.localizedName ?? String(localized: "Unbekannte App"),
                     bundle: app.bundleIdentifier, window: window, field: field, range: range, value: value, selected: selected,
                     richText: richText?.string == selected ? richText : nil, editable: isEditable(field))
    }

    var canReplace: Bool { editable && range != nil && value != nil }

    func matches() -> Bool {
        guard canReplace, Self.isFront(pid), AccessibilityAccess.allows(bundle), let focused = try? Self.focused(pid),
              CFEqual(window, focused.0), CFEqual(field, focused.1),
              Self.isEditable(focused.1), let range, let currentRange = Self.selectedRange(focused.1),
              Self.sameRange(range, currentRange),
              let currentValue: String = Self.attribute(focused.1, kAXValueAttribute),
              currentValue == value else { return false }
        let currentSelection: String? = Self.attribute(focused.1, kAXSelectedTextAttribute)
        if let currentSelection, !currentSelection.isEmpty { return currentSelection == selected }
        let text = currentValue as NSString
        guard range.location >= 0, range.length > 0, range.location <= text.length,
              range.length <= text.length - range.location else { return false }
        return text.substring(with: NSRange(location: range.location, length: range.length)) == selected
    }

    func replace(with result: String, allowReturning: Bool) async throws -> Outcome {
        if allowReturning, !Self.isFront(pid) {
            guard let target = NSRunningApplication(processIdentifier: pid), target.activate() else {
                throw ActionError.target
            }
            for _ in 0..<20 {
                if Self.isFront(pid), matches() { break }
                try await Task.sleep(for: .milliseconds(30))
            }
        }
        guard matches() else { throw ActionError.target }
        let expected = expectedValue(result)
        if result == selected { return .replaced }
        let styled = formattedReplacement(result)
        // Uniform text can use the selection setter. For mixed formatting the RTF route
        // keeps unchanged character spans styled, where the destination accepts it.
        if Self.settable(field, kAXSelectedTextAttribute), !hasMixedFormatting {
            return try await replaceSelection(result, expected: expected)
        }
        if try await Clipboard.paste(result, styled: styled, pid: pid, validate: matches) {
            if valueMatches(expected) { return .replaced }
            if matches(), Self.settable(field, kAXSelectedTextAttribute) {
                return try await replaceSelection(result, expected: expected)
            }
            if matches() { throw ActionError.target }
            return .fallback
        }
        throw ActionError.target
    }

    private func replaceSelection(_ result: String, expected: String?) async throws -> Outcome {
        guard matches() else { throw ActionError.target }
        let status = AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, result as CFString)
        if status == .success {
            for _ in 0..<4 {
                if valueMatches(expected) { return .replaced }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        guard matches() else {
            if status == .success { return .fallback }
            throw ActionError.target
        }
        if try await Clipboard.paste(result, styled: formattedReplacement(result), pid: pid, validate: matches) {
            if valueMatches(expected) { return .replaced }
            if !matches() { return .fallback }
        }
        throw ActionError.target
    }

    private var hasMixedFormatting: Bool {
        guard let richText, richText.length > 0 else { return false }
        var range = NSRange()
        _ = richText.attributes(at: 0, effectiveRange: &range)
        return range.length < richText.length
    }

    private func expectedValue(_ result: String) -> String? {
        guard let range, let value, range.location >= 0, range.length >= 0 else { return nil }
        let text = value as NSString
        guard range.location <= text.length, range.length <= text.length - range.location else { return nil }
        return text.replacingCharacters(in: NSRange(location: range.location, length: range.length), with: result)
    }

    private func valueMatches(_ expected: String?) -> Bool {
        guard let expected else { return false }
        return (Self.attribute(field, kAXValueAttribute) as String?) == expected
    }

    private func formattedReplacement(_ result: String) -> NSAttributedString? {
        guard let richText, richText.length > 0 else { return nil }
        if richText.length > 2000 || result.utf16.count > 2000 {
            var attributes = richText.attributes(at: 0, effectiveRange: nil)
            attributes.removeValue(forKey: .attachment)
            return NSAttributedString(string: result, attributes: attributes)
        }
        // Keep mixed formatting on unchanged spans where the selected text and output overlap.
        let old = Array(richText.string)
        let new = Array(result)
        let changes = new.difference(from: old)
        let inserted = Set(changes.insertions.compactMap { change -> Int? in
            if case let .insert(offset, _, _) = change { return offset }
            return nil
        })
        let removed = Set(changes.removals.compactMap { change -> Int? in
            if case let .remove(offset, _, _) = change { return offset }
            return nil
        })
        let formatted = NSMutableAttributedString(string: "")
        var index = 0
        var offset = 0
        for (newIndex, character) in new.enumerated() {
            if !inserted.contains(newIndex) {
                while index < old.count && removed.contains(index) {
                    offset += String(old[index]).utf16.count
                    index += 1
                }
            }
            var attributes = richText.attributes(at: min(offset, richText.length - 1), effectiveRange: nil)
            attributes.removeValue(forKey: .attachment)
            formatted.append(NSAttributedString(string: String(character), attributes: attributes))
            if !inserted.contains(newIndex), index < old.count {
                offset += String(old[index]).utf16.count
                index += 1
            }
        }
        return formatted
    }

    private static func focused(_ pid: pid_t) throws -> (AXUIElement, AXUIElement) {
        guard !IsSecureEventInputEnabled() else { throw ActionError.protected }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let window = element(app, kAXFocusedWindowAttribute),
              let field = element(app, kAXFocusedUIElementAttribute) else { throw ActionError.selection }
        guard let role: String = attribute(field, kAXRoleAttribute),
              [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXWebArea", kAXStaticTextRole].contains(role)
        else { throw ActionError.protected }
        if let subrole: String = attribute(field, kAXSubroleAttribute),
           subrole == kAXSecureTextFieldSubrole { throw ActionError.protected }
        return (window, field)
    }

    private static func element(_ owner: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value: CFTypeRef = attribute(owner, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func attribute<T>(_ owner: AXUIElement, _ key: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(owner, key as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private static func selectedRange(_ owner: AXUIElement) -> CFRange? {
        guard let value: CFTypeRef = attribute(owner, kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        let axValue = unsafeDowncast(value, to: AXValue.self)
        return AXValueGetValue(axValue, .cfRange, &range) ? range : nil
    }

    private static func settable(_ owner: AXUIElement, _ key: String) -> Bool {
        var allowed = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(owner, key as CFString, &allowed) == .success && allowed.boolValue
    }

    private static func isEditable(_ owner: AXUIElement) -> Bool {
        let enabled: Bool? = attribute(owner, kAXEnabledAttribute)
        guard enabled != false else { return false }
        let reportsEditable: Bool? = attribute(owner, "AXEditable")
        return reportsEditable == true || settable(owner, kAXSelectedTextAttribute) || settable(owner, kAXValueAttribute)
    }

    private static func sameRange(_ a: CFRange, _ b: CFRange) -> Bool {
        a.location == b.location && a.length == b.length
    }

    private static func isFront(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }
}

@MainActor
enum Clipboard {
    struct Backup {
        let items: [[NSPasteboard.PasteboardType: Data]]

        init(_ board: NSPasteboard) {
            items = (board.pasteboardItems ?? []).map { item in
                Dictionary(uniqueKeysWithValues: item.types.compactMap { type in
                    item.data(forType: type).map { (type, $0) }
                })
            }
        }

        func restore(_ board: NSPasteboard, ifUnchanged count: Int) {
            guard board.changeCount == count else { return }
            board.clearContents()
            let restored = items.map { types in
                let item = NSPasteboardItem()
                for (type, data) in types { item.setData(data, forType: type) }
                return item
            }
            if !restored.isEmpty { board.writeObjects(restored) }
        }
    }

    static func copy(_ pid: pid_t) async throws -> (text: String, rich: NSAttributedString?) {
        let board = NSPasteboard.general
        let backup = Backup(board)
        let count = board.changeCount
        guard send(8, pid: pid) else { throw ActionError.target }
        for _ in 0..<24 {
            if board.changeCount != count {
                // A competing clipboard writer may win. Preserve its contents if ownership is ambiguous.
                guard board.changeCount == count + 1,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                    throw ActionError.target
                }
                let owned = board.changeCount
                defer { backup.restore(board, ifUnchanged: owned) }
                guard let text = board.string(forType: .string) else { throw ActionError.selection }
                let rich = board.data(forType: .rtf).flatMap {
                    try? NSAttributedString(data: $0, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                            documentAttributes: nil)
                }
                try Task.checkCancellation()
                return (text, rich)
            }
            // Finish the clipboard transaction even if the operation is cancelled.
            await pause(15)
        }
        try Task.checkCancellation()
        throw ActionError.selection
    }

    static func paste(_ text: String, styled: NSAttributedString?, pid: pid_t,
                      validate: () -> Bool) async throws -> Bool {
        try Task.checkCancellation()
        let board = NSPasteboard.general
        let backup = Backup(board)
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let styled, let data = try? styled.data(from: NSRange(location: 0, length: styled.length),
                                                  documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) {
            item.setData(data, forType: .rtf)
        }
        guard validate() else { return false }
        board.clearContents()
        let written = board.writeObjects([item])
        let count = board.changeCount
        defer { backup.restore(board, ifUnchanged: count) }
        guard written, validate(), board.changeCount == count, send(9, pid: pid) else { return false }
        // The destination may read the board after it receives Command-V.
        await pause(350)
        return true
    }

    static func put(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func pause(_ milliseconds: Int) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(milliseconds)) { continuation.resume() }
        }
    }

    private static func send(_ key: CGKeyCode, pid: pid_t) -> Bool {
        guard !IsSecureEventInputEnabled(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}
