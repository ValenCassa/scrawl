import AppKit

/// Checks GitHub releases and replaces the running app with the latest Scrawl.zip.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    struct Release: Equatable {
        let version: String
        let notes: String
        let downloadURL: URL?
        let pageURL: URL
    }

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case installing
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var lastChecked: Date?
    @Published var checksAutomatically: Bool {
        didSet {
            UserDefaults.standard.set(checksAutomatically, forKey: "checksForUpdates")
            scheduleChecks()
        }
    }

    private static let latestReleaseAPI = URL(string: "https://api.github.com/repos/ValenCassa/scrawl/releases/latest")!
    private static let checkInterval: TimeInterval = 6 * 60 * 60
    private var timer: Timer?

    private init() {
        checksAutomatically = UserDefaults.standard.object(forKey: "checksForUpdates") as? Bool ?? true
    }

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    var availableRelease: Release? {
        if case .available(let release) = status { return release }
        return nil
    }

    func start() {
        scheduleChecks()
        if checksAutomatically { Task { await check() } }
    }

    private func scheduleChecks() {
        timer?.invalidate()
        timer = nil
        guard checksAutomatically else { return }
        let timer = Timer(timeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.check() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @discardableResult
    func check() async -> Status {
        if status == .checking || status == .installing { return status }
        status = .checking
        do {
            var request = URLRequest(url: Self.latestReleaseAPI)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Scrawl/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError("GitHub didn't return a release.")
            }
            let payload = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let version = payload.tagName.hasPrefix("v") ? String(payload.tagName.dropFirst()) : payload.tagName
            let release = Release(
                version: version,
                notes: payload.body ?? "",
                downloadURL: payload.assets.first { $0.name == "Scrawl.zip" }?.browserDownloadURL,
                pageURL: payload.htmlURL
            )
            status = Self.isNewer(version, than: currentVersion) ? .available(release) : .upToDate
        } catch {
            status = .failed(error.localizedDescription)
        }
        lastChecked = Date()
        return status
    }

    func install(_ release: Release) async {
        #if !arch(arm64)
        // Releases are built for Apple Silicon; Intel Macs update through the install script.
        NSWorkspace.shared.open(release.pageURL)
        return
        #endif
        guard let downloadURL = release.downloadURL else {
            NSWorkspace.shared.open(release.pageURL)
            return
        }
        let destination = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path) else {
            status = .failed("Can't write to \(destination.deletingLastPathComponent().path). Reinstall with the install script.")
            return
        }

        status = .installing
        do {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("scrawl-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

            let (downloaded, response) = try await URLSession.shared.download(from: downloadURL)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("The download failed.") }
            let zip = work.appendingPathComponent("Scrawl.zip")
            try FileManager.default.moveItem(at: downloaded, to: zip)

            let unpacked = work.appendingPathComponent("out")
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
            let newApp = unpacked.appendingPathComponent("Scrawl.app")
            guard Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
                throw UpdateError("The download isn't a Scrawl app.")
            }

            // A helper waits for this process to quit, swaps the app in place, then relaunches it.
            let script = """
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            rm -rf "$3" && /usr/bin/ditto "$2" "$3" && /usr/bin/xattr -dr com.apple.quarantine "$3" 2>/dev/null
            /usr/bin/open "$3"
            rm -rf "$4"
            """
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = ["-c", script, "sh", "\(ProcessInfo.processInfo.processIdentifier)", newApp.path, destination.path, work.path]
            try helper.run()
            NSApp.terminate(nil)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func run(_ tool: String, _ arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.terminationHandler = { p in
                if p.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: UpdateError("Couldn't unpack the update."))
                }
            }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
    }
}

private struct UpdateError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private struct GitHubRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL
        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let body: String?
    let htmlURL: URL
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case htmlURL = "html_url"
        case assets
    }
}
