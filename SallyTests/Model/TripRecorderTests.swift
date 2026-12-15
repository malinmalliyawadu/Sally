import Testing
@testable import Sally

/// What the trip log screen shows for each combination of switch and permission.
struct TripRecorderTests {
    typealias State = TripRecorder.State

    func state(
        on: Bool = true, _ permission: TripRecorder.Permission, precise: Bool = true, asking: Bool = false, canAsk: Bool = true
    ) -> State {
        TripRecorder.state(isOn: on, permission: permission, isPrecise: precise, asking: asking, canAskAlways: canAsk)
    }

    @Test func `Off is off, whatever the permission`() {
        for permission in [TripRecorder.Permission.notAsked, .whenInUse, .always, .denied, .restricted] {
            #expect(state(on: false, permission) == .off)
        }
    }

    @Test func `A prompt on screen reads as asking`() {
        #expect(state(.notAsked, asking: true) == .asking)
        #expect(state(.whenInUse, asking: true) == .asking)
    }

    @Test func `While Using only needs Always, asked once and then from Settings`() {
        #expect(state(.whenInUse) == .needsAlways(canAsk: true))
        #expect(state(.whenInUse, canAsk: false) == .needsAlways(canAsk: false))
        #expect(state(.notAsked) == .needsAlways(canAsk: true))
    }

    @Test func `Always with Precise Location records`() {
        #expect(state(.always) == .recording)
        #expect(state(.always, precise: false) == .needsPrecise)
    }

    @Test func `Denied and restricted are their own states`() {
        #expect(state(.denied) == .denied)
        #expect(state(.restricted) == .restricted)
    }
}
