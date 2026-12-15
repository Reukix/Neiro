#if DEBUG
import Darwin
import Foundation

/// Debug builds: notices the main thread blocked (clicks that do nothing, a beach ball) and records for how
/// long, what it was busy with and what led up to it. A thread of its own pings the main queue; no answer within
/// `threshold` is a hang, and until the answer comes it reads the main thread's stack every 10 ms (suspending it
/// for a moment, as a sampling profiler does). The busiest path, named by `atos`, and DevTrace's events from just
/// before go in the log and app_state's `hangs`.
final class HangWatch: @unchecked Sendable {
    struct Hang: Sendable {
        let at: Date
        let seconds: Double
        /// The main thread's busiest path while blocked, outermost first, each frame with its share of samples.
        let stack: [String]
        /// DevTrace's events from the two seconds before it, and during it.
        let before: [DevTrace.Event]
        /// The functions most samples were in, anywhere on the stack, with how many: where the time went when
        /// it's spread over many paths. Neiro's own first, then the rest.
        let hot: [String]
    }

    static let shared = HangWatch()
    /// Blocked this long, it's a hang.
    static let threshold = 0.1
    private static let maxFrames = 512
    private let lock = NSLock()
    private var hangs: [Hang] = []
    private var mainThread: thread_act_t = 0
    /// The main thread's stack, where its frames may be.
    private var mainStackRange: Range<UInt> = 0..<0

    /// On the main thread, from launch, so a slow start counts too.
    @MainActor func start() {
        guard mainThread == 0 else { return }
        mainThread = mach_thread_self()
        let top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        mainStackRange = (top - UInt(pthread_get_stacksize_np(pthread_self())))..<top
        let thread = Thread { [self] in watch() }
        thread.name = "neiro.hang-watch"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    var recent: [Hang] { lock.withLock { hangs } }

    private func watch() {
        let buffer = UnsafeMutableBufferPointer<UInt>.allocate(capacity: Self.maxFrames)
        let stack = mainStackRange
        while true {
            let sent = Date.now
            let answered = DispatchSemaphore(value: 0)
            DispatchQueue.main.async { answered.signal() }
            guard answered.wait(timeout: .now() + Self.threshold) == .timedOut else {
                Thread.sleep(forTimeInterval: 0.05)
                continue
            }
            var stacks: [[UInt]] = []
            repeat {
                let n = mainStack(into: buffer, within: stack)
                if n > 0 { stacks.append(Array(buffer[0..<n].reversed())) }
            } while answered.wait(timeout: .now() + .milliseconds(10)) == .timedOut
            let ended = Date.now
            let path = Self.busiestPath(stacks)
            let unique = Array(Set(stacks.joined()))
            let names = Dictionary(uniqueKeysWithValues: zip(unique, Self.symbolicate(unique)))
            record(Hang(at: sent, seconds: ended.timeIntervalSince(sent),
                        stack: path.map { "\(names[$0.address] ?? "?") ×\($0.count)" },
                        before: DevTrace.shared.between(sent.addingTimeInterval(-2), ended),
                        hot: Self.hottest(stacks, named: names)))
        }
    }

    /// The main thread's return addresses, innermost first, by its frame pointers; how many. Nothing may
    /// allocate while it's suspended (it may hold malloc's lock), hence the buffer made beforehand.
    private func mainStack(into buffer: UnsafeMutableBufferPointer<UInt>, within stack: Range<UInt>) -> Int {
        #if arch(arm64)
        guard thread_suspend(mainThread) == KERN_SUCCESS else { return 0 }
        defer { thread_resume(mainThread) }
        var state = arm_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(count)) {
                thread_get_state(mainThread, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        buffer[0] = Self.strip(UInt(state.__pc))
        var n = 1, frame = UInt(state.__fp)
        while n < buffer.count, frame % 8 == 0, stack.contains(frame), stack.contains(frame + 15),
              let record = UnsafePointer<UInt>(bitPattern: frame) {
            let caller = record[0], returnAddress = Self.strip(record[1])
            guard returnAddress != 0 else { break }
            buffer[n] = returnAddress
            n += 1
            guard caller > frame else { break }
            frame = caller
        }
        return n
        #else
        return 0   // ponytail: no stacks on Intel; x86_thread_state64_t's __rip and __rbp when someone debugs there
        #endif
    }

    /// A code address without its pointer-authentication bits (arm64e system code signs return addresses).
    private static func strip(_ address: UInt) -> UInt { address & 0x0000_7FFF_FFFF_FFFF }

    /// Along the stacks (outermost first), the frame most of them share at each depth, and in how many.
    static func busiestPath(_ stacks: [[UInt]]) -> [(address: UInt, count: Int)] {
        var path: [(address: UInt, count: Int)] = []
        var group = stacks, depth = 0
        while let (address, members) = Dictionary(grouping: group.filter { $0.count > depth }, by: { $0[depth] })
            .max(by: { $0.value.count < $1.value.count }) {
            path.append((address, members.count))
            group = members
            depth += 1
        }
        return path
    }

    /// Functions by how many samples have them anywhere on the stack (once per sample), Neiro's own first.
    static func hottest(_ stacks: [[UInt]], named names: [UInt: String], count: Int = 30) -> [String] {
        var samples: [String: Int] = [:]
        for stack in stacks {
            // By function, not address: one function's many lines count once.
            Set(stack.map { Self.function(names[$0] ?? "?") }).forEach { samples[$0, default: 0] += 1 }
        }
        let ranked = samples.sorted { $0.value > $1.value }.filter { $0.value * 20 >= stacks.count }   // ≥ 5%
        let own = ranked.filter { $0.key.contains("(in Neiro-dev)") }.prefix(count / 2)
        let skipped = ["start ", "NSApplicationMain ", "-[NSApplication run] "]
        let rest = ranked.filter { entry in
            !entry.key.contains("(in Neiro-dev)") && !skipped.contains { entry.key.hasPrefix($0) }
        }
        .prefix(count - own.count)
        return (own + rest).map { "\($0.key) ×\($0.value)" }
    }

    /// "Player.load(_:on:) (in Neiro-dev)" from atos's "Player.load(_:on:) (in Neiro-dev) (Player.swift:310)".
    static func function(_ name: String) -> String {
        name.replacing(/\s\+\s\d+/, with: "").replacing(/\s\([^()]*:\d+\)$/, with: "")
    }

    /// "symbol (in Library) (File.swift:12)" for each address, from `atos` on this process.
    private static func symbolicate(_ addresses: [UInt]) -> [String] {
        let hex = addresses.map { "0x" + String($0, radix: 16) }
        guard !addresses.isEmpty else { return [] }
        let atos = Process(), output = Pipe()
        atos.executableURL = URL(filePath: "/usr/bin/atos")
        // A return address is just past its call: one back names the line that made the call.
        atos.arguments = ["-p", "\(getpid())"] + addresses.enumerated().map { n, address in
            "0x" + String(n > 0 && address > 0 ? address - 1 : address, radix: 16)
        }
        atos.standardOutput = output
        atos.standardError = FileHandle.nullDevice
        guard (try? atos.run()) != nil else { return hex }
        let text = String(bytes: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        atos.waitUntilExit()
        let lines = text.split(separator: "\n").map(String.init)
        return lines.count == addresses.count ? lines : hex
    }

    private func record(_ hang: Hang) {
        lock.withLock {
            hangs.append(hang)
            if hangs.count > 20 { hangs.removeFirst(hangs.count - 20) }
        }
        guard hang.seconds >= 0.25 else { return }   // shorter ones only in app_state's hangs
        // Innermost first: what it was doing, then what called that.
        let line = String(format: "hang: the main thread was blocked %.2fs", hang.seconds)
            + (hang.stack.isEmpty ? "" : " in " + hang.stack.suffix(4).reversed().joined(separator: " ← "))
        Task { @MainActor in devLog(line) }
    }
}
#endif
