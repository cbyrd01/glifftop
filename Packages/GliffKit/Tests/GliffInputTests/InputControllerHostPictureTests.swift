import Testing

@testable import GliffInput

/// The host's reports around confinement's start and a new picture: a pointer hidden at the
/// start keeps its hidden place, and a new stream's reports wait for its picture.
@Suite struct InputControllerHostPictureTests {
    /// 1280×720 logical, one buffer pixel per logical pixel.
    private let geometry = PictureGeometry(
        streamWidth: 1280, streamHeight: 720, viewWidth: 1280, viewHeight: 720, scaleMilli: 1000)
    /// The same output at 2×: a 2560×1440 stream, 1280×720 logical.
    private let doubled = PictureGeometry(
        streamWidth: 2560, streamHeight: 1440, viewWidth: 2560, viewHeight: 1440, scaleMilli: 2000)
    /// A larger picture (a virtual screen resized), 1920×1080 logical: a report past the old
    /// picture's edge is clamped there unless it waits for this one.
    private let wider = PictureGeometry(
        streamWidth: 1920, streamHeight: 1080, viewWidth: 1920, viewHeight: 1080, scaleMilli: 1000)

    /// Capture mode, captured and confined at (100, 100) on `picture`, hidden at `hiddenAt`
    /// (logical), with a new picture announced and not yet drawn with `newPicture`.
    private func confined(
        on picture: PictureGeometry? = nil, hiddenAt: (x: Double, y: Double)? = nil, newPicture: Bool = false
    ) -> InputController {
        var controller = InputController(mode: .confined, keymap: "k1")
        for event: CaptureEvent in [
            .windowKey(true), .appActive(true), .picture(true), .pointerOnPicture(true),
        ] {
            _ = controller.capture(event)
        }
        controller.confine(
            x: 100, y: 100, hostHiddenAt: hiddenAt, newPicture: newPicture, geometry: picture ?? geometry,
            at: .zero)
        return controller
    }

    /// `hostPointer`, callable inside `#expect`.
    private func host(
        _ controller: inout InputController, _ x: Double, _ y: Double, visible: Bool = true,
        geometry: PictureGeometry, at time: Duration
    ) -> Bool {
        controller.hostPointer(x: x, y: y, visible: visible, geometry: geometry, at: time)
    }

    /// A warp on a 2× screen (a workspace change): the virtual pointer goes to the host's point,
    /// not half of it.
    @Test func aWarpOnADoubledScreenIsFollowedInPoints() {
        var controller = confined(on: doubled)
        #expect(host(&controller, 1000, 600, geometry: doubled, at: .seconds(1)))
        #expect(controller.confinedPointer?.x == 1000)
        #expect(controller.confinedPointer?.y == 600)
    }

    @Test func confiningWhileTheHostHidesItsPointerStartsHidden() {
        let controller = confined(hiddenAt: (500, 300))
        #expect(controller.confinedPointer?.visible == false)
    }

    /// Confining just after a new picture was announced: its reports wait for it.
    @Test func confiningDuringANewPicturesWaitWaits() {
        var controller = confined(newPicture: true)
        #expect(!host(&controller, 2000, 1000, geometry: geometry, at: .milliseconds(10)))
        #expect(controller.confinedPointer?.x == 100)
    }

    @Test func theHiddenPlaceReSentOnShowingIsNoWarp() {
        var controller = confined(hiddenAt: (500, 300))
        _ = controller.pointerMoved(dx: 10, dy: 0, at: .zero)
        #expect(!host(&controller, 500, 300, geometry: geometry, at: .seconds(3)))
        #expect(controller.confinedPointer?.x == 110)
        #expect(controller.confinedPointer?.visible == true)
    }

    @Test func aReportBeforeTheNewPictureIsDrawnWaits() {
        var controller = confined()
        controller.hostPictureChanged(at: .zero)
        // A report of the new picture, the old one still drawn: skipped.
        #expect(!host(&controller, 2000, 1000, geometry: geometry, at: .milliseconds(10)))
        #expect(controller.confinedPointer?.x == 100)
    }

    @Test func onceTheNewPictureIsDrawnReportsUseIt() {
        var controller = confined()
        controller.hostPictureChanged(at: .zero)
        #expect(host(&controller, 1000, 600, geometry: doubled, at: .milliseconds(20)))
        #expect(controller.confinedPointer?.x == 1000)
        #expect(controller.confinedPointer?.y == 600)
    }

    @Test func aNewPictureOfTheSameGeometryWaitsOnlyItsLimit() {
        var controller = confined()
        controller.hostPictureChanged(at: .zero)
        #expect(!host(&controller, 500, 300, geometry: geometry, at: .milliseconds(10)))
        #expect(host(&controller, 500, 300, geometry: geometry, at: InputController.newPictureLimit))
        #expect(controller.confinedPointer?.x == 500)
    }

    @Test func aReportOfTheOldPictureUsesItEvenOnceTheNewOneIsDrawn() {
        var controller = confined()
        // No new picture announced yet: the report is clamped to the old picture.
        #expect(host(&controller, 500, 300, geometry: doubled, at: .zero))
        #expect(controller.confinedPointer?.x == 500)
    }

    /// `pictureDrawn`, callable inside `#expect`.
    private func drawn(_ controller: inout InputController, _ geometry: PictureGeometry, at time: Duration)
        -> Bool
    {
        controller.pictureDrawn(geometry, at: time)
    }

    /// A warp that came before its picture: followed once the picture is drawn, though the host
    /// reports nothing more.
    @Test func aSkippedWarpIsFollowedOnceThePictureIsDrawn() {
        var controller = confined()
        controller.hostPictureChanged(at: .zero)
        #expect(!host(&controller, 1800, 1000, geometry: geometry, at: .milliseconds(10)))
        #expect(!drawn(&controller, geometry, at: .milliseconds(20)))
        #expect(drawn(&controller, wider, at: .milliseconds(30)))
        #expect(controller.confinedPointer?.x == 1800)
        #expect(controller.confinedPointer?.y == 1000)
    }

    /// The picture never changes size: at the limit, the skipped warp is followed in it.
    @Test func aSkippedWarpIsFollowedAtTheLimit() {
        var controller = confined()
        controller.hostPictureChanged(at: .zero)
        #expect(!host(&controller, 500, 300, geometry: geometry, at: .milliseconds(10)))
        #expect(drawn(&controller, geometry, at: InputController.newPictureLimit))
        #expect(controller.confinedPointer?.x == 500)
    }

    /// With nothing skipped, a drawn picture only resizes.
    @Test func aDrawnPictureWithNothingSkippedMovesNothing() {
        var controller = confined()
        controller.hostPictureChanged(at: .zero)
        #expect(!drawn(&controller, doubled, at: .milliseconds(30)))
        #expect(controller.confinedPointer?.x == 100)
    }

    /// `followHost`, callable inside `#expect`.
    private func tick(
        _ controller: inout InputController, _ reports: [(x: Double, y: Double, visible: Bool)?],
        _ geometry: PictureGeometry, at time: Duration
    ) -> Bool {
        controller.followHost(reports, drawn: geometry, at: time)
    }

    /// A tick: a warp among its reports is followed.
    @Test func aTickFollowsAWarp() {
        var controller = confined()
        #expect(tick(&controller, [(500, 300, true)], geometry, at: .seconds(2)))
        #expect(controller.confinedPointer?.x == 500)
    }

    /// A tick: a nil report announces a new picture, so the report after it waits, and a later
    /// tick with the new picture drawn follows it.
    @Test func aTickWaitsForANewPicture() {
        var controller = confined()
        #expect(!tick(&controller, [nil, (1800, 1000, true)], geometry, at: .milliseconds(10)))
        #expect(controller.confinedPointer?.x == 100)
        #expect(tick(&controller, [], wider, at: .milliseconds(30)))
        #expect(controller.confinedPointer?.x == 1800)
    }
}
