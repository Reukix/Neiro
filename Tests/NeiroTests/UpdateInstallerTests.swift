import CryptoKit
import Foundation
import Testing
@testable import Neiro

/// The in-place updater against real (fake) app bundles: each test puts an ad-hoc signed "Neiro.app"
/// in a scratch Applications folder, builds a release zip and checksum, and serves them through the
/// injected download. Every failure must leave the installed copy as it was.
struct UpdateInstallerTests {
    private struct Fixture {
        let folder: URL
        var installed: URL { folder.appending(path: "Neiro.app") }

        var installedVersion: String? {
            NSDictionary(contentsOf: installed.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
        }
    }

    private func makeFixture() throws -> Fixture {
        let folder = URL.temporaryDirectory.appending(path: "UpdateInstallerTests-\(UUID())/Applications")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fixture = Fixture(folder: folder)
        try makeApp(at: fixture.installed, version: "0.1.0")
        return fixture
    }

    /// A minimal, ad-hoc signed bundle: an Info.plist and a shell-script executable.
    private func makeApp(at app: URL, id: String = UpdateInstaller.bundleID, version: String, tamper: Bool = false) throws {
        let macOS = app.appending(path: "Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info: NSDictionary = ["CFBundleIdentifier": id, "CFBundleExecutable": "Neiro",
                                  "CFBundleShortVersionString": version, "CFBundlePackageType": "APPL"]
        try info.write(to: app.appending(path: "Contents/Info.plist"))
        let executable = macOS.appending(path: "Neiro")
        try Data("#!/bin/sh\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        try run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
        if tamper { try Data("#!/bin/sh\necho changed\n".utf8).write(to: executable) }
    }

    /// A release as release.yml publishes it: `Neiro.zip` of a fresh bundle, and its `Neiro.zip.sha256`.
    private func makeRelease(id: String = UpdateInstaller.bundleID, version: String, tamper: Bool = false,
                             badChecksum: Bool = false) throws -> UpdateInstaller {
        let build = URL.temporaryDirectory.appending(path: "UpdateInstallerBuild-\(UUID())")
        let app = build.appending(path: "Neiro.app")
        try makeApp(at: app, id: id, version: version, tamper: tamper)
        let zipURL = build.appending(path: "Neiro.zip")
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zipURL.path)
        let zip = try Data(contentsOf: zipURL)
        let hash = badChecksum ? String(repeating: "0", count: 64)
                               : SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined()
        let checksum = Data("\(hash)  \(UpdateInstaller.archive)\n".utf8)
        return UpdateInstaller(download: { url in
            #expect(url.path().contains("/download/v0.2.0/"), "pinned to the version offered")
            return url.lastPathComponent == "\(UpdateInstaller.archive).sha256" ? checksum : zip
        })
    }

    private func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
    }

    @Test func installsInPlaceAndLeavesNothingBehind() async throws {
        let fixture = try makeFixture()
        try await makeRelease(version: "0.2.0").install(version: "0.2.0", replacing: fixture.installed)
        #expect(fixture.installedVersion == "0.2.0")
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.folder.path) == ["Neiro.app"])
    }

    @Test func aChecksumMismatchStopsBeforeTouchingIt() async throws {
        let fixture = try makeFixture()
        await #expect(throws: UpdateInstaller.Failure.checksumMismatch) {
            try await makeRelease(version: "0.2.0", badChecksum: true).install(version: "0.2.0", replacing: fixture.installed)
        }
        #expect(fixture.installedVersion == "0.1.0")
    }

    @Test func anotherAppIsRefused() async throws {
        let fixture = try makeFixture()
        await #expect(throws: UpdateInstaller.Failure.wrongApp) {
            try await makeRelease(id: "com.example.other", version: "0.2.0").install(version: "0.2.0", replacing: fixture.installed)
        }
        #expect(fixture.installedVersion == "0.1.0")
    }

    @Test func anotherVersionThanOfferedIsRefused() async throws {
        let fixture = try makeFixture()
        await #expect(throws: UpdateInstaller.Failure.wrongVersion("0.2.1")) {
            try await makeRelease(version: "0.2.1").install(version: "0.2.0", replacing: fixture.installed)
        }
        #expect(fixture.installedVersion == "0.1.0")
    }

    @Test func aBrokenSignatureIsRefused() async throws {
        let fixture = try makeFixture()
        await #expect(throws: UpdateInstaller.Failure.badSignature) {
            try await makeRelease(version: "0.2.0", tamper: true).install(version: "0.2.0", replacing: fixture.installed)
        }
        #expect(fixture.installedVersion == "0.1.0")
    }

    @Test func aFolderItCantWriteToIsReportedNotAttempted() async throws {
        let fixture = try makeFixture()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: fixture.folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.folder.path) }
        await #expect(throws: UpdateInstaller.Failure.notWritable(fixture.folder.path)) {
            try await makeRelease(version: "0.2.0").install(version: "0.2.0", replacing: fixture.installed)
        }
        #expect(fixture.installedVersion == "0.1.0")
    }
}
