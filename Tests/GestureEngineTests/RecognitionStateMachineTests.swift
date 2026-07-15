import XCTest
@testable import GestureEngine

final class RecognitionStateMachineTests: XCTestCase {
    private let templateA = GestureTemplate(name: "a", samples: [])
    private let templateB = GestureTemplate(name: "b", samples: [])

    private func matchResult(_ template: GestureTemplate) -> ClassificationResult {
        ClassificationResult(template: template, confidence: 0.9, distance: 0.1)
    }

    private var noMatchResult: ClassificationResult {
        ClassificationResult(template: nil, confidence: 0, distance: .infinity)
    }

    func testBelowThresholdWhenNoTemplateMatches() {
        var machine = RecognitionStateMachine(dwellDuration: 0.4, cooldownDuration: 1.0)
        XCTAssertEqual(machine.update(noMatchResult, at: 0), .belowThreshold)
    }

    func testAccumulatesDwellProgressThenFires() {
        var machine = RecognitionStateMachine(dwellDuration: 0.4, cooldownDuration: 1.0)

        guard case .accumulating(let template, let progress) = machine.update(matchResult(templateA), at: 0) else {
            return XCTFail("expected accumulating outcome")
        }
        XCTAssertEqual(template.name, "a")
        XCTAssertEqual(progress, 0, accuracy: 0.001)

        guard case .accumulating(_, let midProgress) = machine.update(matchResult(templateA), at: 0.2) else {
            return XCTFail("expected accumulating outcome")
        }
        XCTAssertEqual(midProgress, 0.5, accuracy: 0.001)

        guard case .fired(let firedTemplate) = machine.update(matchResult(templateA), at: 0.4) else {
            return XCTFail("expected fired outcome")
        }
        XCTAssertEqual(firedTemplate.name, "a")
    }

    func testFiresOnlyOnceThenSuppressesByCooldown() {
        var machine = RecognitionStateMachine(dwellDuration: 0.4, cooldownDuration: 1.0)
        _ = machine.update(matchResult(templateA), at: 0)
        guard case .fired = machine.update(matchResult(templateA), at: 0.4) else {
            return XCTFail("expected fired outcome")
        }

        guard case .suppressedByCooldown(let template, let remaining) = machine.update(matchResult(templateA), at: 0.5) else {
            return XCTFail("expected cooldown suppression")
        }
        XCTAssertEqual(template.name, "a")
        XCTAssertEqual(remaining, 0.9, accuracy: 0.001)

        // Cooldown has elapsed by t=1.4; a fresh hold is required (dwell
        // resets on entering cooldown), so this frame accumulates again
        // rather than re-firing instantly.
        guard case .accumulating = machine.update(matchResult(templateA), at: 1.4) else {
            return XCTFail("expected fresh accumulation after cooldown ends")
        }
    }

    func testResetsDwellWhenMatchedTemplateChanges() {
        var machine = RecognitionStateMachine(dwellDuration: 0.4, cooldownDuration: 1.0)
        _ = machine.update(matchResult(templateA), at: 0)
        _ = machine.update(matchResult(templateA), at: 0.2)

        guard case .accumulating(let template, let progress) = machine.update(matchResult(templateB), at: 0.25) else {
            return XCTFail("expected accumulating outcome for the new template")
        }
        XCTAssertEqual(template.name, "b")
        XCTAssertEqual(progress, 0, accuracy: 0.001)
    }

    func testResetsDwellWhenMatchIsLost() {
        var machine = RecognitionStateMachine(dwellDuration: 0.4, cooldownDuration: 1.0)
        _ = machine.update(matchResult(templateA), at: 0)
        XCTAssertEqual(machine.update(noMatchResult, at: 0.1), .belowThreshold)

        guard case .accumulating(_, let progress) = machine.update(matchResult(templateA), at: 0.15) else {
            return XCTFail("expected fresh accumulation after losing the match")
        }
        XCTAssertEqual(progress, 0, accuracy: 0.001)
    }
}
