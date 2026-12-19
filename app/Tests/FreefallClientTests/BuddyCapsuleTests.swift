import CoreGraphics
import Foundation
import Testing

import FreefallCore
@testable import FreefallClient

/// One drop, one capsule: what the capsule carries in each state, and where
/// it sits. (Design: design/glide-ui-rebuild-2026-12-19, "On screen: the buddy".)
@Suite struct BuddyCapsuleTests {
    @Test func idleShowsTheDropAlone() {
        let m = BuddyModel()
        #expect(m.capsule == nil)
        m.handsFree = true
        #expect(m.capsule == nil)  // hands-free is a ring on the drop, not words
    }

    @Test func listeningCarriesTheLiveWordsThenThinkingQuotesThem() {
        let m = BuddyModel()
        m.setLabel("Listening")
        #expect(m.capsule == .listening(words: nil))
        m.transcript("search for Je")
        #expect(m.capsule == .listening(words: "search for Je"))
        m.transcript("search for Jev")
        m.setLabel("Thinking")
        #expect(m.capsule == .thinking(heard: "search for Jev"))
    }

    @Test func aTypedTaskThinksWithoutOldWords() {
        let m = BuddyModel()
        m.transcript("open mail")
        m.set(state: .done)
        m.setLabel("Thinking")
        #expect(m.capsule == .thinking(heard: nil))
    }

    @Test func workingShowsTheStepAndItsCountOnlyWhenKnown() {
        let m = BuddyModel()
        m.setLabel("Working", detail: "Typing in Search")
        #expect(m.capsule == .working(step: "Typing in Search", progress: nil))
        m.stepProgress = .init(index: 2, total: 4)
        #expect(m.capsule == .working(step: "Typing in Search", progress: .init(index: 2, total: 4)))
        m.set(state: .done)
        #expect(m.stepProgress == nil)
    }

    @Test func aQuestionComesFirstThenAnErrorThenAnAnswer() {
        let m = BuddyModel()
        m.say("Found one result.")
        guard case .answer? = m.capsule else { Issue.record("an answer opens the card"); return }
        m.showError("Can't find Search")
        #expect(m.capsule == .error("Can't find Search"))
        m.requestConfirm(id: "c", summary: "Press Search", countdown: 5)
        guard case .confirm? = m.capsule else { Issue.record("the question wins"); return }
    }

    @Test func stoppedIsGreyNotAmber() {
        let m = BuddyModel()
        m.set(state: .paused, text: "Stopped")
        #expect(m.isStopped)
        #expect(m.capsule == .stopped("Stopped"))
        #expect(DropTone(m.state, stopped: true) == .grey)
        #expect(DropTone(.waiting, stopped: false) == .amber)  // amber means only "needs you"
        #expect(DropTone(.done, stopped: false) == .green)
        m.set(state: .paused, text: "Paused")
        #expect(!m.isStopped && m.capsule == .paused("Paused"))
    }

    @Test func doneSaysHowLongTheTaskTook() {
        let m = BuddyModel()
        m.setLabel("Working", detail: "Pressing Search")
        m.set(state: .done)
        guard case .done(let text, let took)? = m.capsule else { Issue.record("done capsule"); return }
        #expect(text == "Done" && took != nil)
        // "Back online" is not a task: no duration.
        let n = BuddyModel()
        n.set(state: .done, text: "Back online")
        #expect(n.capsule == .done("Back online", took: nil))
    }

    @Test func closeStopsWorkButOnlyClosesAnAnswerAStopOrAnError() {
        let m = BuddyModel()
        var stops = 0
        m.onStop = { stops += 1 }
        m.setLabel("Working", detail: "Typing")
        m.closeCapsule()
        #expect(stops == 1)
        m.say("Hi")
        m.closeCapsule()
        #expect(m.bubble == nil && stops == 1)
        m.showError("Oops")
        m.closeCapsule()
        #expect(m.state == .idle && m.capsule == nil && stops == 1)
        m.set(state: .paused, text: "Stopped")
        m.closeCapsule()
        #expect(m.state == .idle && stops == 1)
    }

    @Test func anAnswerWaitsWhileThePointerRestsOnIt() {
        var b = BuddyModel.Bubble(text: "Found one result.", style: .say, start: 0)
        let end = 10.0
        #expect(b.expired(at: end))
        b.hold = 8
        #expect(!b.expired(at: end) && b.opacity(at: end) == 1)
    }

    @Test func theQuestionReadsAsAQuestion() {
        #expect(ConfirmPill.question("Press Search") == "Press Search?")
        #expect(ConfirmPill.question("Send it?") == "Send it?")
    }

    // MARK: Placement

    let screen = CGSize(width: 1440, height: 900)
    let est = CGSize(width: 300, height: 32)

    @Test func theCapsuleSitsRightOfTheDropCentredOnIt() {
        let p = OverlayRootView.capsulePlacement(.working(step: "x", progress: nil), center: CGPoint(x: 400, y: 300),
                                                 estimate: est, reach: 19, screen: screen)
        #expect(p.side == .right && p.anchor == CGPoint(x: 419, y: 300))
    }

    @Test func itFlipsLeftNearTheRightEdge() {
        let p = OverlayRootView.capsulePlacement(.working(step: "x", progress: nil), center: CGPoint(x: 1300, y: 300),
                                                 estimate: est, reach: 19, screen: screen)
        #expect(p.side == .left && p.anchor.x == 1281)
    }

    @Test func aQuestionAboutAControlGoesBelowSoItNeverCoversIt() {
        var c = BuddyModel.Confirm(id: "c", summary: "Press Search", total: 5, start: 0)
        let free = OverlayRootView.capsulePlacement(.confirm(c), center: CGPoint(x: 400, y: 300), estimate: est, reach: 19, screen: screen)
        #expect(free.side == .right)
        c.target = CGPoint(x: 387, y: 287)
        let parked = OverlayRootView.capsulePlacement(.confirm(c), center: CGPoint(x: 400, y: 300), estimate: est, reach: 19, screen: screen)
        #expect(parked.side == .below && parked.anchor.y == 319)
        let low = OverlayRootView.capsulePlacement(.confirm(c), center: CGPoint(x: 400, y: 880), estimate: est, reach: 19, screen: screen)
        #expect(low.side == .above)
    }

    @Test func aPreviewedTargetIsRememberedOnTheQuestion() {
        let m = BuddyModel()
        m.preview(to: CGPoint(x: 500, y: 400))
        m.requestConfirm(id: "c", summary: "Press Search", countdown: 5)
        #expect(m.confirm?.target == CGPoint(x: 500, y: 400))
    }
}

/// A capsule with buttons must not run away from the pointer reaching for it.
@Suite struct CapsuleReachTests {
    @Test func theDropHoldsStillWhileThePointerReachesForItsCapsule() {
        let m = BuddyModel()
        m.say("Found one result.")
        m.pillRect = CGRect(x: 500, y: 300, width: 280, height: 80)
        #expect(m.reachingForCapsule(CGPoint(x: 460, y: 280)))
        #expect(!m.reachingForCapsule(CGPoint(x: 100, y: 100)))
        m.bubble = nil
        m.set(state: .done)
        #expect(!m.reachingForCapsule(CGPoint(x: 520, y: 320)))  // Done has nothing to press
    }
}

/// The rebuild's gaps, closed (2026-12-19): the step count from a routine,
/// the amber outline on the control Glide asks about, Guide's steps card.
@Suite struct BuddyGapTests {
    @Test func aRoutineStepCountDecodesAndNonsenseIsIgnored() throws {
        func label(_ json: String) throws -> LabelUpdated { try JSONDecoder().decode(LabelUpdated.self, from: Data(json.utf8)) }
        let p = try #require(try label(#"{"label":"Working","step":2,"steps":4}"#).progress)
        #expect(p.index == 2 && p.total == 4)
        #expect(try label(#"{"label":"Working"}"#).progress == nil)  // a planner run
        #expect(try label(#"{"label":"Working","step":5,"steps":4}"#).progress == nil)
        #expect(try label(#"{"label":"Working","step":1,"steps":1}"#).progress == nil)  // "1 of 1" says nothing
    }

    @Test func theCountStaysWhileGlideAsksAndGoesWhenTheTaskEnds() {
        let m = BuddyModel()
        m.setLabel("Working")
        m.stepProgress = .init(index: 2, total: 4)
        m.set(state: .waiting, text: "Waiting for you")
        #expect(m.stepProgress == .init(index: 2, total: 4))
        m.setLabel("Working")
        #expect(m.capsule == .working(step: "Working", progress: .init(index: 2, total: 4)))
        m.set(state: .done)
        #expect(m.stepProgress == nil)
    }

    @Test func theAskedAboutControlIsOutlinedOnlyForTheCurrentPreview() {
        let m = BuddyModel()
        let button = CGPoint(x: 336, y: 152), rect = CGRect(x: 304, y: 139, width: 64, height: 26)
        m.outlineTarget(rect, at: button)  // no preview: ignored
        #expect(m.previewRect == nil)
        m.preview(to: button)
        m.outlineTarget(rect, at: CGPoint(x: 10, y: 10))  // a stale lookup for another point
        #expect(m.previewRect == nil)
        m.outlineTarget(rect, at: button)
        m.requestConfirm(id: "c1", summary: "Press Search", countdown: 3)
        #expect(m.confirm?.targetRect == rect)
        m.answerConfirm(false)
        #expect(m.confirm == nil && m.previewRect == nil)  // declined: the outline goes with the preview
    }

    @Test func aLookupThatLandsAfterTheQuestionStillOutlines() {
        let m = BuddyModel()
        let button = CGPoint(x: 336, y: 152), rect = CGRect(x: 304, y: 139, width: 64, height: 26)
        m.preview(to: button)
        m.requestConfirm(id: "c1", summary: "Press Search", countdown: 3)
        #expect(m.confirm?.targetRect == nil)
        m.outlineTarget(rect, at: button)
        #expect(m.confirm?.targetRect == rect)
    }

    @Test func onlyAControlSizedElementHoldingThePointIsOutlined() {
        let p = CGPoint(x: 50, y: 20)
        #expect(TargetOutline.fits(CGRect(x: 20, y: 10, width: 64, height: 26), role: "AXButton", point: p))
        #expect(!TargetOutline.fits(CGRect(x: 20, y: 10, width: 64, height: 26), role: "AXWindow", point: p))
        #expect(!TargetOutline.fits(CGRect(x: 0, y: 0, width: 900, height: 600), role: "AXTextArea", point: p))  // a pane
        #expect(!TargetOutline.fits(CGRect(x: 200, y: 10, width: 64, height: 26), role: "AXButton", point: p))
    }

    @Test func theQuestionClearsTheOutlinedControlNotJustTheDrop() {
        let c = BuddyModel.Confirm(id: "c", summary: "Press Search", total: 3, start: 0, target: CGPoint(x: 400, y: 300))
        let tall = CGRect(x: 380, y: 260, width: 60, height: 90)  // reaches 50 pt below the drop
        let p = OverlayRootView.capsulePlacement(.confirm(c), center: CGPoint(x: 400, y: 300), estimate: CGSize(width: 300, height: 32),
                                                 reach: 19, screen: CGSize(width: 1440, height: 900), target: tall)
        #expect(p.side == .below && p.anchor.y >= tall.maxY)
    }

    @Test func guideShowsItsStepsWithTheNewestCurrent() {
        let m = BuddyModel()
        m.setLabel("Working")
        m.guideStep("Type the name")
        m.guideStep("Type the name")  // pointed at again: still one step
        m.guideStep("Press Search")
        #expect(m.capsule == .guide(steps: ["Type the name", "Press Search"], current: 1))
        m.set(state: .done)
        #expect(m.capsule == .guide(steps: ["Type the name", "Press Search"], current: 1))  // the user still clicks
        m.setLabel("Thinking")  // a new task
        #expect(m.guideSteps.isEmpty)
    }

    @Test func closingGuideEndsItAndStopsATaskStillRunning() {
        let m = BuddyModel()
        var stopped = false
        m.onStop = { stopped = true }
        m.setLabel("Working")
        m.guideStep("Press Search")
        m.closeCapsule()
        #expect(stopped && m.guideSteps.isEmpty)
    }

    @Test func theStepsCardGoesAfterItsTimeOnceTheTaskIsOver() {
        let m = BuddyModel()
        m.setLabel("Working")
        m.guideStep("Press Search")
        m.set(state: .done)
        m.advance(pointer: CGPoint(x: -9999, y: -9999), now: BuddyModel.now + BuddyModel.guideCardSeconds + 1)
        #expect(m.guideSteps.isEmpty)
    }
}

/// The working capsule says the step, not just "Working" (2026-12-19).
@Suite struct BuddyDoingTests {
    @Test func aRunningCommandNamesTheStepAndAnotherWorkingLabelKeepsIt() {
        let m = BuddyModel()
        m.setLabel("Thinking")
        m.setLabel("Working")
        m.doing("Pressing Search")
        #expect(m.capsule == .working(step: "Pressing Search", progress: nil))
        m.setLabel("Working")  // the brain's next "Working": the step stays
        #expect(m.capsule == .working(step: "Pressing Search", progress: nil))
    }

    @Test func aQuestionKeepsItsWordsAndAYesGoesBackToTheStep() {
        let m = BuddyModel()
        m.setLabel("Working")
        m.doing("Pressing Search")
        m.set(state: .waiting, text: "Waiting for you")
        m.doing("Typing \u{201C}x\u{201D}")  // ignored on screen while Glide asks
        #expect(m.labelText == "Waiting for you")
        m.set(state: .working, text: m.doingText)
        #expect(m.capsule == .working(step: "Typing \u{201C}x\u{201D}", progress: nil))
    }

    @Test func theNextTaskStartsWithoutTheLastTasksStep() {
        let m = BuddyModel()
        m.setLabel("Working")
        m.doing("Pressing Search")
        m.set(state: .done)
        m.setLabel("Thinking")
        m.setLabel("Working")
        #expect(m.capsule == .working(step: "Working", progress: nil))
    }
}

/// The dot (design decision, 2026-12-19): smaller than the pointer, locked to it, hidden
/// when Glide is idle.
@Suite struct BuddyDotTests {
    @Test func theDotIsSmallerThanThePointer() {
        #expect(Theme.Buddy.dotSize <= 8)
    }

    @Test func itMovesExactlyWithThePointerEveryFrame() {
        let m = BuddyModel()
        let t0 = BuddyModel.now
        var p = CGPoint(x: 500, y: 400)
        m.advance(pointer: p, now: t0)
        m.advance(pointer: p, now: t0 + 2)  // any glide home is over
        for i in 1...5 {
            p = CGPoint(x: p.x + 7, y: p.y - 3)  // a small move each frame
            m.advance(pointer: p, now: t0 + 2 + Double(i) / 60)
            #expect(m.pose.tip == BuddyModel.rest(for: p))
        }
    }

    @Test func comingBackFromFarAwayItGlidesInsteadOfJumping() {
        let m = BuddyModel()
        let t0 = BuddyModel.now
        m.fly(to: CGPoint(x: 1200, y: 800))
        m.advance(pointer: CGPoint(x: 100, y: 100), now: t0 + 3)  // landed far from the pointer
        m.advance(pointer: CGPoint(x: 100, y: 100), now: t0 + 3.02)
        #expect(m.pose.tip != BuddyModel.rest(for: CGPoint(x: 100, y: 100)))  // on its way, not there yet
        m.advance(pointer: CGPoint(x: 100, y: 100), now: t0 + 6)
        m.advance(pointer: CGPoint(x: 100, y: 100), now: t0 + 6.02)
        #expect(m.pose.tip == BuddyModel.rest(for: CGPoint(x: 100, y: 100)))
    }

    @Test func hiddenWhenIdleShownWhileItDoesSomething() {
        let m = BuddyModel()
        let t = BuddyModel.now + 5
        #expect(!m.showsDot(at: t))
        m.handsFree = true
        #expect(!m.showsDot(at: t))  // hands-free alone: the menu bar says it, not the dot
        m.setLabel("Listening")
        #expect(m.showsDot(at: t))
        m.set(state: .idle)
        m.say("Found one result.")
        #expect(m.showsDot(at: BuddyModel.now))  // an answer on screen keeps it
    }
}
