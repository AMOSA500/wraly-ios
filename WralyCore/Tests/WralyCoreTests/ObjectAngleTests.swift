import XCTest
@testable import WralyCore

final class ObjectAngleTests: XCTestCase {
    private func frame(pitch: Double, roll: Double = 0, box: Rect2? = Rect2(x: 0.3, y: 0.3, width: 0.4, height: 0.4)) -> FrameSnapshot {
        var s = FrameSnapshot(timestamp: 0, personCount: 0,
                              attitude: DeviceAttitude(pitchDegrees: pitch, rollDegrees: roll), camera: Fixture.camera)
        s.salientObject = box
        return s
    }
    private let a = ObjectAngleAdvisor()
    private func ids(_ s: FrameSnapshot, _ k: SubjectKind) -> [String] { a.evaluate(s, kind: k).map(\.id) }

    func testFoodWantsOverheadOr45() {
        XCTAssertFalse(ids(frame(pitch: -88), .food).contains("obj.angle"))
        XCTAssertFalse(ids(frame(pitch: -45), .food).contains("obj.angle"))
        let level = a.evaluate(frame(pitch: -5), kind: .food).first { $0.id == "obj.angle" }
        XCTAssertEqual(level?.cue, .tiltDown)
        XCTAssertEqual(level?.severity, .fix)
        XCTAssertTrue(ids(frame(pitch: -68), .food).contains("obj.angle"), "between 45° and overhead")
    }

    func testDocumentFlatAndProductSlightlyAbove() {
        XCTAssertTrue(ids(frame(pitch: -60), .document).contains("obj.angle"))
        XCTAssertFalse(ids(frame(pitch: -85), .document).contains("obj.angle"))
        XCTAssertFalse(ids(frame(pitch: -20), .product).contains("obj.angle"))
        XCTAssertEqual(a.evaluate(frame(pitch: -70), kind: .product).first?.cue, .lowerPhone)
        XCTAssertEqual(a.evaluate(frame(pitch: 5), kind: .product).first?.cue, .raisePhone)
    }

    func testPetAtEyeLevel() {
        XCTAssertEqual(a.evaluate(frame(pitch: -50), kind: .pet).first?.cue, .lowerPhone)
        XCTAssertTrue(a.evaluate(frame(pitch: 0), kind: .pet).isEmpty)
    }

    func testLevelOnlyWhenNotPointingDown() {
        XCTAssertTrue(ids(frame(pitch: -20, roll: 8), .product).contains("obj.level"))
        XCTAssertFalse(ids(frame(pitch: -85, roll: 8), .document).contains("obj.level"))
    }

    func testFramingTheObject() {
        XCTAssertTrue(ids(frame(pitch: -20, box: Rect2(x: 0, y: 0.2, width: 1, height: 0.5)), .product).contains("obj.cut"))
        let edge = a.evaluate(frame(pitch: -20, box: Rect2(x: 0, y: 0.3, width: 0.4, height: 0.4)), kind: .product)
        XCTAssertEqual(edge.first { $0.id == "obj.edge" }?.cue, .moveLeft)
        XCTAssertTrue(ids(frame(pitch: -20, box: Rect2(x: 0.45, y: 0.45, width: 0.1, height: 0.1)), .product).contains("obj.small"))
        XCTAssertTrue(a.evaluate(frame(pitch: -20), kind: .product).isEmpty, "well placed, good angle")
    }
}
