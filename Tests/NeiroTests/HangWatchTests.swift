#if DEBUG
import Testing
@testable import Neiro

/// The dev harness's hang report: the frames most of the main thread's samples share, depth by depth.
@Suite struct HangWatchTests {
    @Test func busiestPathFollowsTheMostSamples() {
        let stacks: [[UInt]] = [[1, 2, 3], [1, 2, 3], [1, 2, 4], [1, 5], [9]]
        let path = HangWatch.busiestPath(stacks)
        #expect(path.map(\.address) == [1, 2, 3])
        #expect(path.map(\.count) == [4, 3, 2])
        #expect(HangWatch.busiestPath([]).isEmpty)
    }

    @Test func hottestCountsEachFunctionOncePerSample() {
        let names: [UInt: String] = [1: "main (in Neiro-dev) (NeiroApp.swift:0)", 2: "Card.body (in Neiro-dev) (Card.swift:3)",
                                     3: "Card.body (in Neiro-dev) (Card.swift:9)", 4: "layout (in SwiftUICore) + 12"]
        let hot = HangWatch.hottest([[1, 2, 3, 4], [1, 4]], named: names)
        #expect(hot == ["main (in Neiro-dev) ×2", "Card.body (in Neiro-dev) ×1", "layout (in SwiftUICore) ×2"])
    }
}
#endif
