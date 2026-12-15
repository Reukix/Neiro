import Observation
import Testing
@testable import Neiro

@MainActor @Observable private final class Watched {
    var value = 0
    var other = 0
    @ObservationIgnored var seen: [Int] = []
}

/// `observeChanges`, which stands in for macOS 26's `Observations`: the value now, then one call per turn of
/// changes to what it reads, none for what it doesn't, and none once the task is cancelled.
@MainActor
struct ObserveChangesTests {
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    @Test func callsNowThenOncePerTurnOfChanges() async {
        let watched = Watched()
        let watching = Task {
            await observeChanges { watched.value } _: { watched.seen.append($0) }
        }
        await settle()
        #expect(watched.seen == [0])

        watched.value = 1
        watched.value = 2
        await settle()
        #expect(watched.seen == [0, 2])

        watched.other = 5
        await settle()
        #expect(watched.seen == [0, 2])

        watching.cancel()
        await watching.value
        watched.value = 3
        await settle()
        #expect(watched.seen == [0, 2])
    }
}
