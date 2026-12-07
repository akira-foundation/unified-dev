import Testing
@testable import Core

@Suite("How wide a row of equal segments asks to be")
struct EqualSegmentsLayoutTests {
    private let agents = [72.0, 38.0, 27.0, 66.0, 41.0, 63.0]

    @Test("asked for its ideal, it answers with its floor rather than its natural width")
    func idealIsTheFloor() {
        #expect(EqualSegmentsLayout.width(proposed: nil, labelWidths: agents) == 528)
        #expect(EqualSegmentsLayout.width(proposed: .infinity, labelWidths: agents) == 528)
    }

    @Test("the six agents fit the row an 850 point Settings window leaves them")
    func sixAgentsFitTheDefaultRow() {
        #expect(EqualSegmentsLayout.width(proposed: 570, labelWidths: agents) == 570)
    }

    @Test("a row narrower than the widest label times the count is refused")
    func belowTheFloorKeepsTheFloor() {
        #expect(EqualSegmentsLayout.width(proposed: 300, labelWidths: agents) == 528)
    }

    @Test("every segment is as wide as the widest label plus its padding")
    func floorFollowsTheWidestLabel() {
        #expect(EqualSegmentsLayout.minimumWidth(labelWidths: [10, 50]) == 132)
        #expect(EqualSegmentsLayout.minimumWidth(labelWidths: []) == 0)
    }
}
