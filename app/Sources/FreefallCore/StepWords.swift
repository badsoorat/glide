import Foundation

/// What Glide is doing right now, in a few plain words, for the capsule
/// beside the drop: "Typing “Jev”", "Pressing Search", "Pressing ⌘L".
/// Present tense; the panel's history keeps the past tense (`Step.words`).
/// Nil for lines the user does not see happen (say, done, notes, tasks, key
/// holds): the capsule keeps its last words.
public enum StepWords {
    /// Typed text and element names are cut to these lengths (characters).
    static let textLimit = 20
    static let nameLimit = 24

    /// `element`: the name of the element an element line acts on (app text,
    /// shown only on this Mac's screen).
    public static func doing(_ c: Command, element: String? = nil) -> String? {
        let name = cut(element ?? "", nameLimit)
        switch c {
        case .type(let t): return "Typing \(quoted(t))"
        case .typeElement(_, let t): return "Typing \(quoted(t))" + (name.isEmpty ? "" : " in \(name)")
        case .click(_, _, let button, let count):
            if count >= 2 { return "Double-clicking" }
            return button == .right ? "Right-clicking" : "Clicking"
        case .double: return "Double-clicking"
        case .press(let keys): return "Pressing \(self.keys(keys))"
        case .pressElement: return name.isEmpty ? "Pressing" : "Pressing \(name)"
        case .focusElement: return name.isEmpty ? "Going to a field" : "Going to \(name)"
        case .scroll: return "Scrolling"
        case .drag: return "Dragging"
        case .move: return "Moving"
        case .wait: return "Waiting for the app"
        case .inspect: return "Looking closer"
        case .open(let target): return "Opening \(cut(target, nameLimit))"
        case .copyRegion: return "Copying a picture"
        case .pointAt(_, _, let l), .pointElement(_, let l):
            let label = cut(l, nameLimit)
            return label.isEmpty ? "Pointing" : "Showing \(label)"
        case .draw: return "Drawing"
        default: return nil
        }
    }

    /// "cmd+shift+t" -> "⌘⇧T"; "return" -> "Return".
    static func keys(_ keys: [String]) -> String {
        let mods: [String: String] = ["cmd": "⌘", "command": "⌘", "shift": "⇧", "alt": "⌥", "option": "⌥",
                                      "opt": "⌥", "ctrl": "⌃", "control": "⌃", "fn": "fn "]
        let named: [String: String] = ["return": "Return", "enter": "Return", "esc": "Esc", "escape": "Esc",
                                       "tab": "Tab", "space": "Space", "delete": "Delete", "backspace": "Delete",
                                       "up": "↑", "down": "↓", "left": "←", "right": "→",
                                       "pageup": "Page Up", "pagedown": "Page Down", "home": "Home", "end": "End"]
        var prefix = "", rest: [String] = []
        for k in keys {
            let l = k.lowercased()
            if let m = mods[l] { prefix += m; continue }
            rest.append(named[l] ?? (l.count == 1 ? l.uppercased() : k.prefix(1).uppercased() + k.dropFirst()))
        }
        return prefix + rest.joined(separator: "+")
    }

    static func quoted(_ t: String) -> String { "\u{201C}\(cut(t, textLimit))\u{201D}" }

    /// One line, at most `limit` characters, with "…" when cut; cut at a
    /// word when one ends in the second half.
    static func cut(_ s: String, _ limit: Int) -> String {
        let line = s.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.count > limit else { return t }
        var head = String(t.prefix(limit - 1))
        if let space = head.lastIndex(of: " "), head.distance(from: head.startIndex, to: space) >= limit / 2 {
            head = String(head[..<space])
        }
        return head.trimmingCharacters(in: .whitespaces) + "…"
    }
}
