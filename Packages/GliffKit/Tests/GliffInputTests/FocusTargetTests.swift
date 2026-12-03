import Testing

@testable import GliffInput

/// Where a window's activation puts the remote pointer, so the host's focus follows it: the
/// Mac pointer over the picture, else where the remote cursor was, else the centre.
@Suite struct FocusTargetTests {
    private let retina = PictureGeometry(
        streamWidth: 2560, streamHeight: 1440, viewWidth: 2560, viewHeight: 1440, scaleMilli: 2000)
    /// A 2560×1440 output at scale 1 streamed at 1280×720: upstream's scale carries the shrink.
    private let downscaled = PictureGeometry(
        streamWidth: 1280, streamHeight: 720, viewWidth: 2560, viewHeight: 1440, scaleMilli: 500)
    /// Measured screens: the host reports its pointer in output-local logical
    /// coordinates (`hyprctl cursorpos` less the monitor's position).
    private let scale2 = PictureGeometry(
        streamWidth: 3024, streamHeight: 1690, viewWidth: 3024, viewHeight: 1690, scaleMilli: 2000)
    private let scale15 = PictureGeometry(
        streamWidth: 3024, streamHeight: 1686, viewWidth: 3024, viewHeight: 1686, scaleMilli: 1500)
    /// A 2560×1440 monitor mirrored into 1280×720.
    private let shrunkMirror = PictureGeometry(
        streamWidth: 1280, streamHeight: 720, viewWidth: 1280, viewHeight: 720, scaleMilli: 500)

    private func at(_ point: (x: Double, y: Double)?, _ x: Double, _ y: Double) -> Bool {
        point.map { $0 == (x, y) } ?? false
    }

    @Test func theMacPointerWins() {
        let target = FocusTarget.target(
            macPointer: (x: 12, y: 34), cursor: (x: 1000, y: 500), geometry: retina)
        #expect(at(target, 12, 34))
    }

    @Test func theCursorIsNext() {
        let cursor = (x: 1000.0, y: 500.0)
        #expect(at(FocusTarget.target(macPointer: nil, cursor: cursor, geometry: retina), 1000, 500))
        #expect(at(FocusTarget.target(macPointer: nil, cursor: cursor, geometry: downscaled), 1000, 500))
    }

    @Test func theCursorIsLogicalAtScale2() {
        #expect(at(FocusTarget.target(macPointer: nil, cursor: (x: 756, y: 423), geometry: scale2), 756, 423))
    }

    @Test func theCursorIsLogicalAtScaleOneAndAHalf() {
        #expect(
            at(FocusTarget.target(macPointer: nil, cursor: (x: 1008, y: 562), geometry: scale15), 1008, 562))
    }

    @Test func theCursorIsLogicalOnAShrunkMirror() {
        let target = FocusTarget.target(macPointer: nil, cursor: (x: 2048, y: 864), geometry: shrunkMirror)
        #expect(at(target, 2048, 864))
    }

    /// A cursor hidden while typing is still where the person left it, and the host's focus
    /// with it.
    @Test func aHiddenCursorStillCounts() {
        let cursor = (x: 1000.0, y: 500.0)
        #expect(at(FocusTarget.target(macPointer: nil, cursor: cursor, geometry: retina), 1000, 500))
    }

    @Test func noCursorGivesTheCentre() {
        #expect(at(FocusTarget.target(macPointer: nil, cursor: nil, geometry: retina), 640, 360))
        #expect(at(FocusTarget.target(macPointer: nil, cursor: nil, geometry: downscaled), 1280, 720))
    }

    @Test func aCursorPastTheEdgeIsClamped() {
        #expect(at(FocusTarget.clamped(x: 9000, y: 5000, geometry: retina), 1280, 720))
    }

    @Test func aNegativeCursorIsClamped() {
        #expect(at(FocusTarget.clamped(x: -5, y: -1, geometry: downscaled), 0, 0))
    }

    /// Before a picture there is nowhere to send the pointer: no nudge.
    @Test func aPictureWithNoSizeGivesNoTarget() {
        let empty = PictureGeometry(
            streamWidth: 0, streamHeight: 0, viewWidth: 0, viewHeight: 0, scaleMilli: 1000)
        #expect(
            FocusTarget.target(macPointer: nil, cursor: (x: 10, y: 10), geometry: empty) == nil
        )
        #expect(FocusTarget.target(macPointer: nil, cursor: nil, geometry: empty) == nil)
    }
}
