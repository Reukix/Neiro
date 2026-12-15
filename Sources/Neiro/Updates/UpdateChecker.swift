import AppKit
import Foundation
import Observation

/// Looks for a newer Neiro on GitHub at launch, then daily or weekly (Settings › General), and says so
/// quietly: an item in the menu bar panel, a dot on the menu bar icon until the user has looked, and
/// one notification per version. Each opens the update window (`UpdateView`): the notes since this
/// version, then Update Now, which installs it in place (`UpdateInstaller`) and restarts Neiro.
@MainActor @Observable
final class UpdateChecker {
    enum InstallState: Equatable {
        case idle, installing, failed(String)
    }

    /// A release newer than this build, if the last check found one.
    private(set) var available: AppRelease?
    /// True until `available` has been looked at: the dot on the menu bar icon.
    private(set) var isUnseen = false
    /// Where Update Now is at: the update window's footer and the menu bar item follow it.
    private(set) var installState = InstallState.idle
    private(set) var isChecking = false
    /// The last check that reached GitHub; remembered so Weekly survives relaunches.
    private(set) var lastChecked: Date?
    /// Why the last check failed, for Settings and Check for Updates…; nil once one gets through.
    private(set) var checkError: String?

    /// This build's `CFBundleShortVersionString`. Nil, so the checker is off, under `swift run` (no bundle)
    /// and in Neiro-dev, a debug build (package.sh): an update would replace it with the released app.
    let currentVersion: String?

    private static let lastCheckedKey = "updateLastChecked"
    private static let notifiedVersionKey = "updateNotifiedVersion"
    private static let seenVersionKey = "updateSeenVersion"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fetch: @Sendable () async throws -> AppRelease?
    @ObservationIgnored private let notify: @MainActor (AppRelease, String) async -> Void
    @ObservationIgnored private let installer: @Sendable (AppRelease) async throws -> Void
    @ObservationIgnored private let restart: @MainActor () -> Void
    @ObservationIgnored private var schedule: Task<Void, Never>?

    /// The parameters are for tests; the app uses GitHub, real notifications, and really restarts.
    init(
        currentVersion: String? = Bundle.main.bundleIdentifier == UpdateInstaller.bundleID
            ? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String : nil,
        defaults: UserDefaults = .standard,
        fetch: @escaping @Sendable () async throws -> AppRelease? = AppRelease.fetchLatest,
        notify: @escaping @MainActor (AppRelease, String) async -> Void = UpdateNotifications.post,
        installer: @escaping @Sendable (AppRelease) async throws -> Void = UpdateChecker.installOverRunningApp,
        restart: @escaping @MainActor () -> Void = UpdateChecker.relaunch
    ) {
        self.currentVersion = currentVersion
        self.defaults = defaults
        self.fetch = fetch
        self.notify = notify
        self.installer = installer
        self.restart = restart
        lastChecked = defaults.object(forKey: Self.lastCheckedKey) as? Date
    }

    private var frequency: UpdateFrequency {
        defaults.string(forKey: UpdateFrequency.key).flatMap(UpdateFrequency.init) ?? .standard
    }

    /// Checks shortly after launch (so it never competes with restoring the session; an update found
    /// before a relaunch shows again), then whenever the frequency says one is due. Looked at every
    /// minute, so Every 5 Minutes keeps to five and a changed setting or a long sleep is picked up
    /// without a timer per setting.
    func start() {
        guard currentVersion != nil else {
            return devLog("update: not the released app (swift run or Neiro-dev), not checking")
        }
        schedule?.cancel()
        schedule = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if self?.frequency != .never { await self?.check() }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self else { return }
                if frequency.isDue(lastChecked: lastChecked) { await check() }
            }
        }
    }

    /// `userAsked`: Check Now or Check for Updates…, whose answer the user is already looking at, so
    /// it's seen and needs no notification.
    func check(userAsked: Bool = false) async {
        guard let currentVersion, !isChecking, installState != .installing else { return }
        isChecking = true
        let latest: AppRelease?
        do {
            latest = try await fetch()
        } catch {
            isChecking = false
            checkError = error.localizedDescription
            return devLog("update check failed: \(error.localizedDescription)")
        }
        isChecking = false
        checkError = nil
        lastChecked = .now
        defaults.set(lastChecked, forKey: Self.lastCheckedKey)
        guard let latest, AppRelease.isNewer(latest.version, than: currentVersion) else {
            available = nil
            isUnseen = false
            return
        }
        available = latest
        devLog("update: v\(latest.version) is available")
        if userAsked {
            markSeen()
            defaults.set(latest.version, forKey: Self.notifiedVersionKey)
        } else {
            isUnseen = defaults.string(forKey: Self.seenVersionKey) != latest.version
            await notifyOnce(latest, current: currentVersion)
        }
    }

    /// The menu bar panel was opened, or the update window, with the update in it.
    func markSeen() {
        guard let available else { return }
        isUnseen = false
        defaults.set(available.version, forKey: Self.seenVersionKey)
    }

    /// One notification per version, remembered so daily checks and relaunches never repeat it.
    private func notifyOnce(_ release: AppRelease, current: String) async {
        guard defaults.string(forKey: Self.notifiedVersionKey) != release.version else { return }
        defaults.set(release.version, forKey: Self.notifiedVersionKey)
        await notify(release, current)
    }

    /// Update Now: installs `available` over this copy, then restarts into it. A failure shows in the
    /// update window, with the release page as the way out; the installed copy is left as it was.
    func install() {
        guard let release = available, installState != .installing else { return }
        markSeen()
        installState = .installing
        Task {
            do {
                try await installer(release)
                restart()
            } catch {
                devLog("update install failed: \(error.localizedDescription)")
                installState = .failed(error.localizedDescription)
            }
        }
    }

    func openReleasePage() {
        guard let available else { return }
        NSWorkspace.shared.open(available.url)
    }

    /// Forgets a failed attempt when the update window closes, so it opens fresh next time.
    func clearFailure() {
        if case .failed = installState { installState = .idle }
    }

    nonisolated static func installOverRunningApp(_ release: AppRelease) async throws {
        try await UpdateInstaller().install(version: release.version, replacing: Bundle.main.bundleURL)
    }

    static func relaunch() {
        UpdateInstaller.relaunchAfterExit(Bundle.main.bundleURL)
        NSApp.terminate(nil)
    }
}
