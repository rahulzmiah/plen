import AppKit
import Observation
import Security

/// Keeps Plen current from its GitHub releases. When a release newer than the running version appears,
/// it downloads the DMG, checks the app inside is signed by the same developer as this one, swaps it in
/// for the running copy and relaunches.
@MainActor
@Observable
final class Updater {
    static let shared = Updater()
    static let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    enum State: Equatable {
        case idle, checking, upToDate
        case available(String)
        case installing(String)
        case failed
    }

    private(set) var state: State = .idle
    /// Install new releases without asking. When off, they wait behind a menu item.
    var automatic: Bool {
        didSet { UserDefaults.standard.set(automatic, forKey: "autoUpdate") }
    }

    private var pending: Release?
    private var loop: Task<Void, Never>?
    private let latest = URL(string: "https://api.github.com/repos/rahulzmiah/plen/releases/latest")!
    private let session = URLSession(configuration: .ephemeral)

    private init() {
        automatic = UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true
    }

    var busy: Bool {
        switch state {
        case .checking, .installing: true
        default: false
        }
    }

    var menuTitle: String {
        switch state {
        case .idle: "Check for Updates"
        case .checking: "Checking for Updates…"
        case .upToDate: "Plen \(Self.currentVersion) is Up to Date"
        case .available(let version): "Install Plen \(version)"
        case .installing(let version): "Installing Plen \(version)…"
        case .failed: "Update Failed · Try Again"
        }
    }

    /// Checks shortly after launch and then every few hours.
    func start() {
        #if !DEBUG
        loop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                await self?.check(background: true)
                try? await Task.sleep(for: .seconds(4 * 3600))
            }
        }
        #endif
    }

    /// The menu item: installs the update on offer, otherwise looks for one.
    func act() {
        Task {
            if case .available = state, let pending {
                await install(pending, background: false)
            } else {
                await check(background: false)
            }
        }
    }

    private func check(background: Bool) async {
        guard !busy else { return }
        if background, case .available = state, !automatic { return }
        state = .checking
        do {
            var request = URLRequest(url: latest)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.feed }
            let release = try JSONDecoder().decode(Release.self, from: data)
            guard release.dmg != nil, Self.isNewer(release.version, than: Self.currentVersion) else {
                state = background ? .idle : .upToDate
                return
            }
            pending = release
            if automatic {
                await install(release, background: background)
            } else {
                state = .available(release.version)
            }
        } catch {
            // A background check that fails just tries again next time round.
            state = background ? .idle : .failed
        }
    }

    private func install(_ release: Release, background: Bool) async {
        guard let dmg = release.dmg else { return }
        state = .installing(release.version)
        let bundle = Bundle.main.bundleURL
        do {
            let (download, response) = try await session.download(from: dmg)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.feed }
            let staged = try await Task.detached {
                try Self.stage(dmg: download, version: release.version, replacing: bundle)
            }.value
            // Don't pull the panel out from under someone who's looking at it.
            while background, FlightStore.shared.panelOpen {
                try await Task.sleep(for: .seconds(2))
            }
            try Self.swap(staged, into: bundle)
            relaunch(bundle)
        } catch {
            NSLog("Plen update to %@ failed: %@", release.version, String(describing: error))
            state = .failed
        }
    }

    private func relaunch(_ bundle: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; open -n \"$0\"", bundle.path]
        try? process.run()
        NSApp.terminate(nil)
    }

    static func isNewer(_ version: String, than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }

    // MARK: Staging

    /// Unpacks the app from the DMG into a scratch folder on the same volume as the running app and
    /// returns it once it has passed every check.
    nonisolated private static func stage(dmg: URL, version: String, replacing bundle: URL) throws -> URL {
        let files = FileManager.default
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundle, create: true)
        do {
            let image = work.appendingPathComponent("Plen.dmg")
            try files.moveItem(at: dmg, to: image)
            let mount = work.appendingPathComponent("mount")
            try run("/usr/bin/hdiutil", "attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path)
            defer { try? run("/usr/bin/hdiutil", "detach", mount.path, "-force") }

            let staged = work.appendingPathComponent(bundle.lastPathComponent)
            try files.copyItem(at: mount.appendingPathComponent("Plen.app"), to: staged)
            try verify(staged, version: version)
            return staged
        } catch {
            try? files.removeItem(at: work)
            throw error
        }
    }

    /// The new app must be the version the release claims, and carry a valid signature with this app's
    /// identifier from this app's developer team.
    nonisolated private static func verify(_ app: URL, version: String) throws {
        let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard plist?["CFBundleShortVersionString"] as? String == version else { throw UpdateError.version }

        var me: SecCode?
        var myself: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &myself) == errSecSuccess, let myself,
              SecCodeCopySigningInformation(myself, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [String: Any],
              let team = info[kSecCodeInfoTeamIdentifier as String] as? String,
              let identifier = info[kSecCodeInfoIdentifier as String] as? String
        else { throw UpdateError.signature }

        let text = "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
        var requirement: SecRequirement?
        var code: SecStaticCode?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate),
                                         requirement) == errSecSuccess
        else { throw UpdateError.signature }
    }

    /// Moves the running bundle aside and the new one into its place, putting the old one back if that fails.
    nonisolated private static func swap(_ staged: URL, into bundle: URL) throws {
        let files = FileManager.default
        let work = staged.deletingLastPathComponent()
        let old = work.appendingPathComponent("old.app")
        defer { try? files.removeItem(at: work) }
        try files.moveItem(at: bundle, to: old)
        do {
            try files.moveItem(at: staged, to: bundle)
        } catch {
            try? files.moveItem(at: old, to: bundle)
            throw error
        }
    }

    nonisolated private static func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.tool(tool) }
    }
}

private enum UpdateError: Error {
    case feed, version, signature
    case tool(String)
}

private struct Release: Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let browser_download_url: URL
    }

    let tag_name: String
    let assets: [Asset]

    var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }
    var dmg: URL? { assets.first { $0.name.hasSuffix(".dmg") }?.browser_download_url }
}
