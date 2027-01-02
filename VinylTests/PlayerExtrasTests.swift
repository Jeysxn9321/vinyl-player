import XCTest
@testable import Vinyl

final class PlayerExtrasTests: XCTestCase {
    private func check(_ x: [Float], seconds: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(x.count, Int(seconds * SoundSynth.rate), file: file, line: line)
        XCTAssertTrue(x.allSatisfy { !$0.isNaN && abs($0) <= 1 }, file: file, line: line)
        XCTAssertTrue(x.contains { abs($0) > 0.01 }, "silent", file: file, line: line)
    }

    func testSounds() {
        check(SoundSynth.needleDrop(), seconds: 0.9)
        check(SoundSynth.needleLift(), seconds: 0.25)
    }

    func testCrackleLoopsWithoutASeam() throws {
        let x = SoundSynth.crackle(seconds: 12, rate: SoundSynth.rate)
        check(x, seconds: 12)
        let first = try XCTUnwrap(x.first), last = try XCTUnwrap(x.last)
        XCTAssertLessThan(abs(first - last), 0.1)
        XCTAssertEqual(x, SoundSynth.crackle(seconds: 12, rate: SoundSynth.rate))   // seeded: the same every time
    }

    func testWavHeader() {
        let d = SoundSynth.wav([0, 1, -1])
        XCTAssertEqual(d.count, 44 + 6)
        XCTAssertEqual(String(decoding: d.prefix(4), as: UTF8.self), "RIFF")
    }

    func testKeepAwake() {
        XCTAssertFalse(KeepAwake.decide(setting: false, playing: true, sleepArmed: false))
        XCTAssertFalse(KeepAwake.decide(setting: true, playing: false, sleepArmed: false))
        XCTAssertTrue(KeepAwake.decide(setting: true, playing: true, sleepArmed: false))
        XCTAssertTrue(KeepAwake.decide(setting: false, playing: false, sleepArmed: true))
    }

    private func step(_ current: Int, _ mode: RepeatMode, forward: Bool = true, ended: Bool = false,
                      order: [Int] = [0, 1, 2]) -> [Int] {
        let r = DemoQueue.step(order: order, current: current, forward: forward, ended: ended, repeatMode: mode)
        return [r.index, r.playing ? 1 : 0]
    }

    func testDemoNextPreviousAndRepeat() {
        XCTAssertEqual(step(0, .off), [1, 1])
        XCTAssertEqual(step(2, .off), [0, 0])                  // the end: back to the start, stopped
        XCTAssertEqual(step(2, .all), [0, 1])
        XCTAssertEqual(step(0, .all, forward: false), [2, 1])
        XCTAssertEqual(step(0, .off, forward: false), [0, 1])
        XCTAssertEqual(step(1, .one, ended: true), [1, 1])
        XCTAssertEqual(step(1, .one), [2, 1])                  // a skip leaves the repeated song
        XCTAssertEqual(step(2, .off, order: [2, 0, 1]), [0, 1])
    }

    func testDemoShuffle() {
        XCTAssertEqual(DemoQueue.order(count: 3, current: 1, shuffle: false), [0, 1, 2])
        let mixed = DemoQueue.order(count: 3, current: 1, shuffle: true)
        XCTAssertEqual(mixed.first, 1)
        XCTAssertEqual(mixed.sorted(), [0, 1, 2])
    }
}
