import Testing

@testable import FreefallCore

/// The working capsule's words: what Glide does now, in plain words.
@Suite struct StepWordsTests {
    @Test func everyActingLineSaysWhatItDoes() {
        #expect(StepWords.doing(.type(text: "Jev")) == "Typing \u{201C}Jev\u{201D}")
        #expect(StepWords.doing(.pressElement(n: 7), element: "Search") == "Pressing Search")
        #expect(StepWords.doing(.pressElement(n: 7)) == "Pressing")
        #expect(StepWords.doing(.typeElement(n: 9, text: "Jev"), element: "Name") == "Typing \u{201C}Jev\u{201D} in Name")
        #expect(StepWords.doing(.click(x: 1, y: 2, button: .left, count: 1)) == "Clicking")
        #expect(StepWords.doing(.click(x: 1, y: 2, button: .left, count: 2)) == "Double-clicking")
        #expect(StepWords.doing(.click(x: 1, y: 2, button: .right, count: 1)) == "Right-clicking")
        #expect(StepWords.doing(.open(target: "Safari")) == "Opening Safari")
        #expect(StepWords.doing(.scroll(x: 0, y: 0, dx: 0, dy: 3)) == "Scrolling")
    }

    @Test func keysReadLikeTheMenuBar() {
        #expect(StepWords.doing(.press(keys: ["cmd", "l"])) == "Pressing ⌘L")
        #expect(StepWords.doing(.press(keys: ["cmd", "shift", "t"])) == "Pressing ⌘⇧T")
        #expect(StepWords.doing(.press(keys: ["return"])) == "Pressing Return")
    }

    @Test func linesTheUserDoesNotSeeHappenKeepTheLastWords() {
        #expect(StepWords.doing(.say(text: "hi")) == nil)
        #expect(StepWords.doing(.done(text: "ok")) == nil)
        #expect(StepWords.doing(.note(text: "x")) == nil)
        #expect(StepWords.doing(.releaseMouse) == nil)
    }

    @Test func longTextAndNamesAreCutToOneShortLine() {
        let typed = StepWords.doing(.type(text: "a very long message that goes on and on"))!
        #expect(typed.hasSuffix("…\u{201D}") && typed.count <= "Typing ".count + 22)
        #expect(StepWords.doing(.type(text: "first line\nsecond line")) == "Typing \u{201C}first line\u{201D}")
        #expect(StepWords.doing(.pressElement(n: 1), element: "A button with a very long accessible name") == "Pressing A button with a very…")
    }
}
