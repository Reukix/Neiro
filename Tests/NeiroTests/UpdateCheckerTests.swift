import Foundation
import Testing
@testable import Neiro

/// The checker's bookkeeping (the item, the dot, one notification per version, Update Now) with
/// GitHub, the notification center, the installer and the restart all stubbed: nothing here quits
/// the test runner or touches the network.
@MainActor
struct UpdateCheckerTests {
    /// Notifications the stub "posted", by version.
    final class Banners { var posted: [String] = [] }
    /// Restarts asked for; the real one would quit the runner.
    final class Restarts { var count = 0 }

    private static func freshDefaults() -> UserDefaults {
        let name = "neiro-tests-\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private static func checker(
        current: String? = "0.1.0", latest: String? = "0.2.0", offline: Bool = false,
        defaults: UserDefaults = freshDefaults(), banners: Banners = Banners(),
        installer: @escaping @Sendable (AppRelease) async throws -> Void = { _ in throw URLError(.cancelled) },
        restarts: Restarts = Restarts()
    ) -> UpdateChecker {
        UpdateChecker(
            currentVersion: current, defaults: defaults,
            fetch: {
                if offline { throw URLError(.notConnectedToInternet) }
                return latest.map { AppRelease(version: $0, url: URL(string: "https://github.com/OWNER/Neiro/releases")!) }
            },
            notify: { release, _ in banners.posted.append(release.version) },
            installer: installer,
            restart: { restarts.count += 1 }
        )
    }

    /// Polls (up to a second) until `done`, letting Update Now's task run.
    private static func wait(until done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aNewerReleaseIsOfferedWithADotAndOneNotification() async {
        let banners = Banners()
        let checker = Self.checker(banners: banners)
        await checker.check()
        #expect(checker.available?.version == "0.2.0")
        #expect(checker.isUnseen)
        #expect(checker.lastChecked != nil)
        #expect(banners.posted == ["0.2.0"])

        await checker.check()   // the daily re-check
        #expect(checker.available?.version == "0.2.0")
        #expect(banners.posted == ["0.2.0"])
    }

    @Test func upToDateAheadOrNoReleasesShowNothing() async {
        let banners = Banners()
        for latest in ["0.1.0", "0.0.9", nil] {
            let checker = Self.checker(latest: latest, banners: banners)
            await checker.check()
            #expect(checker.available == nil)
            #expect(!checker.isUnseen)
            #expect(checker.lastChecked != nil, "it reached GitHub")
        }
        #expect(banners.posted.isEmpty)
    }

    @Test func theNotificationIsOncePerVersionAcrossLaunches() async {
        let defaults = Self.freshDefaults()
        let banners = Banners()
        await Self.checker(defaults: defaults, banners: banners).check()
        await Self.checker(defaults: defaults, banners: banners).check()   // relaunched
        #expect(banners.posted == ["0.2.0"])
        await Self.checker(latest: "0.3.0", defaults: defaults, banners: banners).check()
        #expect(banners.posted == ["0.2.0", "0.3.0"])
    }

    @Test func seenClearsTheDotKeepsTheOfferAndIsRemembered() async {
        let defaults = Self.freshDefaults()
        let checker = Self.checker(defaults: defaults)
        await checker.check()
        checker.markSeen()
        #expect(!checker.isUnseen)
        #expect(checker.available != nil)

        let relaunched = Self.checker(defaults: defaults)
        await relaunched.check()
        #expect(!relaunched.isUnseen)
        #expect(relaunched.available != nil)

        let newer = Self.checker(latest: "0.3.0", defaults: defaults)
        await newer.check()
        #expect(newer.isUnseen, "a newer version dots again")
    }

    @Test func aCheckTheUserAskedForIsSeenAndNeverNotified() async {
        let defaults = Self.freshDefaults()
        let banners = Banners()
        let checker = Self.checker(defaults: defaults, banners: banners)
        await checker.check(userAsked: true)
        #expect(checker.available?.version == "0.2.0")
        #expect(!checker.isUnseen)
        await Self.checker(defaults: defaults, banners: banners).check()   // the next scheduled one
        #expect(banners.posted.isEmpty)
    }

    @Test func aFailedCheckSaysWhyAndChangesNothingElse() async {
        let banners = Banners()
        let checker = Self.checker(offline: true, banners: banners)
        await checker.check()
        #expect(checker.checkError != nil)
        #expect(checker.lastChecked == nil)
        #expect(checker.available == nil)
        #expect(banners.posted.isEmpty)
    }

    @Test func noBundleVersionMeansNoChecks() async {
        let banners = Banners()
        let checker = Self.checker(current: nil, banners: banners)
        await checker.check()
        #expect(checker.lastChecked == nil)
        #expect(checker.available == nil)
        #expect(banners.posted.isEmpty)
    }

    @Test func updateNowInstallsThenRestarts() async throws {
        let restarts = Restarts()
        let checker = Self.checker(installer: { _ in try await Task.sleep(for: .milliseconds(50)) }, restarts: restarts)
        await checker.check()
        checker.install()
        #expect(checker.installState == .installing)
        #expect(!checker.isUnseen)
        await checker.check()
        #expect(checker.available?.version == "0.2.0", "no checks mid-install")
        try await Self.wait { restarts.count > 0 }
        #expect(restarts.count == 1)
        #expect(checker.installState == .installing, "it stays up until Neiro quits")
    }

    @Test func aFailedInstallSaysWhyAndNeverRestarts() async throws {
        let restarts = Restarts()
        let checker = Self.checker(installer: { _ in throw UpdateInstaller.Failure.checksumMismatch }, restarts: restarts)
        await checker.check()
        checker.install()
        try await Self.wait { checker.installState != .installing }
        #expect(checker.installState == .failed("The download didn't match its checksum."))
        #expect(checker.available != nil, "still on offer")
        #expect(restarts.count == 0)
        checker.clearFailure()   // the window closed
        #expect(checker.installState == .idle)
    }
}
