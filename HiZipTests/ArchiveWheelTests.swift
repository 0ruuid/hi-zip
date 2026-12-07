import AppKit
import XCTest
@testable import HiZip

final class ArchiveWheelTests: XCTestCase {
    func testRecordsAndPersistsCombinationKey() throws {
        let shortcut = try XCTUnwrap(ArchiveWheelKey(event: keyEvent(flags: [.control, .option, .shift], keyCode: 40, character: "K")))
        XCTAssertEqual(shortcut.keycaps, ["⌃", "⌥", "⇧", "K"])
        XCTAssertEqual(shortcut.keyCode, 40)
        XCTAssertEqual(try JSONDecoder().decode(ArchiveWheelKey.self, from: JSONEncoder().encode(shortcut)), shortcut)
    }

    func testRejectsPlainKeysEscapeAndRepeat() {
        XCTAssertNil(ArchiveWheelKey(event: keyEvent(flags: [], keyCode: 40, character: "k")))
        XCTAssertNil(ArchiveWheelKey(event: keyEvent(flags: [.shift], keyCode: 40, character: "K")))
        XCTAssertNil(ArchiveWheelKey(event: keyEvent(flags: [.control], keyCode: 53, character: "\u{1b}")))
        XCTAssertNil(ArchiveWheelKey(event: keyEvent(flags: [.control], keyCode: 40, character: "k", repeated: true)))
    }

    private func keyEvent(flags: NSEvent.ModifierFlags, keyCode: UInt16, character: String, repeated: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: character, charactersIgnoringModifiers: character,
                         isARepeat: repeated, keyCode: keyCode)!
    }

    func testTwoShortTapsTriggerOnSecondReleaseAndReset() {
        var taps = ArchiveWheelDoubleTap()
        XCTAssertFalse(taps.update(isDown: true, at: 1))
        XCTAssertFalse(taps.update(isDown: false, at: 1.1))
        XCTAssertFalse(taps.update(isDown: true, at: 1.3))
        XCTAssertTrue(taps.update(isDown: false, at: 1.4))
        XCTAssertFalse(taps.update(isDown: true, at: 1.45))
        XCTAssertFalse(taps.update(isDown: false, at: 1.5))
    }

    func testDoubleTapWorksWhenOnlyStandardModifierFlagsArePresent() throws {
        let key = ArchiveWheelTrigger.leftControl
        var taps = ArchiveWheelDoubleTap()
        XCTAssertFalse(taps.update(isDown: try XCTUnwrap(key.pressState(keyCode: 59, flags: .control)), at: 1))
        XCTAssertFalse(taps.update(isDown: try XCTUnwrap(key.pressState(keyCode: 59, flags: [])), at: 1.17))
        XCTAssertFalse(taps.update(isDown: try XCTUnwrap(key.pressState(keyCode: 59, flags: .control)), at: 1.55))
        XCTAssertTrue(taps.update(isDown: try XCTUnwrap(key.pressState(keyCode: 59, flags: [])), at: 1.74))
        XCTAssertNil(key.pressState(keyCode: 62, flags: .control))
        XCTAssertNil(key.pressState(keyCode: 59, flags: [.control, .option]))
        XCTAssertNil(key.pressState(keyCode: 59, flags: .init(rawValue: NSEvent.ModifierFlags.control.rawValue | key.sideMasks.opposite)))
    }

    func testLongPressAndSlowPairDoNotTrigger() {
        var taps = ArchiveWheelDoubleTap()
        XCTAssertFalse(taps.update(isDown: true, at: 1))
        XCTAssertFalse(taps.update(isDown: false, at: 1.7))
        XCTAssertFalse(taps.update(isDown: true, at: 1.8))
        XCTAssertFalse(taps.update(isDown: false, at: 1.9))
        XCTAssertFalse(taps.update(isDown: true, at: 2.5))
        XCTAssertFalse(taps.update(isDown: false, at: 2.6))
    }

    func testDoubleTapAllowsSystemPaceWithoutTriggeringOnSecondPress() {
        var taps = ArchiveWheelDoubleTap()
        XCTAssertFalse(taps.update(isDown: true, at: 1, interval: 0.5))
        XCTAssertFalse(taps.update(isDown: false, at: 1.33, interval: 0.5))
        XCTAssertFalse(taps.update(isDown: true, at: 1.79, interval: 0.5))
        XCTAssertTrue(taps.update(isDown: false, at: 2.14, interval: 0.5))
    }

    func testInterruptedTapCannotTrigger() {
        var taps = ArchiveWheelDoubleTap()
        XCTAssertFalse(taps.update(isDown: true, at: 1))
        XCTAssertFalse(taps.update(isDown: false, at: 1.1))
        XCTAssertFalse(taps.update(isDown: true, at: 1.2))
        taps.reset() // A chord, click, or app switch interrupts the gesture.
        XCTAssertFalse(taps.update(isDown: false, at: 1.3))
    }

    func testActionsDistinguishSingleArchiveBatchAndZIPNamedFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = dir.appendingPathComponent("one.zip")
        let second = dir.appendingPathComponent("two.tar.gz")
        let folder = dir.appendingPathComponent("folder.zip")
        try Data().write(to: first)
        try Data().write(to: second)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        XCTAssertEqual(ArchiveWheelAction.available(for: []), [])
        XCTAssertEqual(ArchiveWheelAction.available(for: [first]), [.compress, .extract, .browse])
        XCTAssertEqual(ArchiveWheelAction.available(for: [first, second]), [.compress, .extract])
        XCTAssertEqual(ArchiveWheelAction.available(for: [first, folder]), [.compress])
    }
}
