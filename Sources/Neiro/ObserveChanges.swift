import Observation

/// Calls `body` with what `value` reads now, then again after each change to it, until the task is
/// cancelled: `Observations`, which needs macOS 26. Changes made in one main-actor turn arrive as one
/// call, and a change made while `body` runs as one more.
@MainActor
func observeChanges<T>(_ value: () -> T, _ body: @MainActor (T) async -> Void) async {
    while !Task.isCancelled {
        let (changed, change) = AsyncStream.makeStream(of: Void.self)
        let now = withObservationTracking(value) { change.yield() }
        await body(now)
        for await _ in changed { break }   // ends at once when the task is cancelled
    }
}
