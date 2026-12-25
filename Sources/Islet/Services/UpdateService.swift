import AppKit
import CryptoKit
import NotchCore
import ServiceManagement

/// Looks for a newer build on GitHub, downloads it and swaps it in at a quiet moment.
@MainActor
final class UpdateService: ObservableObject {
    enum Status: Equatable {
        case off, checking, current, downloading, notInApplications
        case ready(build: Int)
        case failed(String)
    }

    @Published private(set) var status = Status.off

    static let repository = "ollieross24-commits/islet"

    /// 0 for a copy built on this Mac, which never replaces itself.
    let build = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    /// Set by the app: true when a restart would interrupt something.
    var isBusy: () -> Bool = { false }

    /// Optional GitHub token. Only the automated test uses it, because GitHub limits anonymous checks from shared networks.
    private let keyFile = UpdateInstaller.folder.appendingPathComponent("update-key")
    private let defaults = UserDefaults.standard
    private var timers: [Timer] = []
    private var wakeObserver: NSObjectProtocol?
    private var prepared: (app: URL, build: Int)?
    private var isWorking = false

    // MARK: Starting

    /// Gives a freshly installed copy its lasting signature before anything asks for a permission.
    /// Returns true when Islet is about to restart.
    func adoptSignature() -> Bool {
        guard build > 0, UpdateInstaller.canReplaceItself, defaults.integer(forKey: "skippedBuild") != build else { return false }
        do {
            guard let app = try UpdateInstaller.prepareSignedCopyOfSelf() else { return false }
            return restart(into: app, build: build)
        } catch {
            UpdateInstaller.log("Could not sign itself: \(error)")
            return false
        }
    }

    func start() {
        FileManager.default.createFile(atPath: UpdateInstaller.startedMarker.path, contents: nil)
        // The login item belongs to the old signature, so it can need registering again.
        if defaults.bool(forKey: "restoreLoginItem") {
            defaults.removeObject(forKey: "restoreLoginItem")
            if SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
        }
        let last = defaults.integer(forKey: "lastBuild")
        if last > 0, build > last {
            Services.shared.notch.show(HUD(symbol: "checkmark.circle.fill", title: "Islet", value: nil, detail: "Updated"), for: 3)
        }
        defaults.set(build, forKey: "lastBuild")

        guard build > 0 else { return }
        guard UpdateInstaller.canReplaceItself else {
            status = .notInApplications
            return
        }
        let checks = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in onMain { self?.check() } }
        checks.tolerance = 60
        let quiet = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in onMain { self?.installIfQuiet() } }
        quiet.tolerance = 5
        timers = [checks, quiet]
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // Wi-Fi needs a moment after waking.
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { onMain { self?.check() } }
        }
        check()
    }

    // MARK: Checking

    func check() {
        guard build > 0, UpdateInstaller.canReplaceItself, !isWorking else { return }
        isWorking = true
        if prepared == nil { status = .checking }
        Task {
            do { try await fetch() } catch { status = .failed(describe(error)) }
            isWorking = false
        }
    }

    private func fetch() async throws {
        // Another tag can be followed to try a branch: defaults write app.islet.notch updateTag preview-<branch>
        let tag = defaults.string(forKey: "updateTag") ?? "preview"
        let address = URL(string: "https://api.github.com/repos/\(Self.repository)/releases/tags/\(tag)")!
        let (json, response) = try await URLSession.shared.data(for: request(address, accept: "application/vnd.github+json"))
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 403, 429: throw UpdateInstaller.Failure(message: "GitHub is limiting checks from this network. Trying again later.")
        case 404: throw UpdateInstaller.Failure(message: "No published version was found. One may be uploading right now.")
        case let code: throw UpdateInstaller.Failure(message: "GitHub answered with error \(code ?? 0).")
        }
        guard let release = Release(json: json) else { throw UpdateInstaller.Failure(message: "GitHub's answer wasn't a version Islet can read.") }
        if let prepared, prepared.build >= release.build { return }
        guard release.build > build else {
            status = .current
            return
        }
        guard release.build != defaults.integer(forKey: "skippedBuild") else {
            throw UpdateInstaller.Failure(message: "Build \(release.build) couldn't be installed, so Islet kept this one.")
        }

        status = .downloading
        let (zip, download) = try await URLSession.shared.download(for: request(release.zip, accept: "application/octet-stream"), delegate: DropTokenOnRedirect())
        defer { try? FileManager.default.removeItem(at: zip) }
        guard (download as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateInstaller.Failure(message: "The download didn't finish.") }
        prepared = nil
        let app = try await Task.detached(priority: .utility) {
            if let expected = release.sha256 {
                let actual = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
                guard actual == expected else { throw UpdateInstaller.Failure(message: "The download was damaged.") }
            }
            return try UpdateInstaller.prepare(zip: zip, build: release.build)
        }.value
        prepared = (app, release.build)
        status = .ready(build: release.build)
        if Services.shared.settings.autoUpdate {
            installIfQuiet()
        } else {
            Services.shared.notch.show(HUD(symbol: "arrow.down.circle.fill", title: "Islet update", value: nil, detail: "Ready"), for: 5)
        }
    }

    private func request(_ url: URL, accept: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("Islet", forHTTPHeaderField: "User-Agent")
        if let key = try? String(contentsOf: keyFile, encoding: .utf8) { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return request
    }

    // MARK: Installing

    func installIfQuiet() {
        guard Services.shared.settings.autoUpdate, !isBusy() else { return }
        install()
    }

    func install() {
        guard let prepared, FileManager.default.fileExists(atPath: prepared.app.path) else { return }
        _ = restart(into: prepared.app, build: prepared.build)
    }

    private func restart(into app: URL, build: Int) -> Bool {
        do {
            if SMAppService.mainApp.status == .enabled { defaults.set(true, forKey: "restoreLoginItem") }
            try UpdateInstaller.swapAfterQuit(to: app, build: build)
            prepared = nil
            NSApp.terminate(nil)
            return true
        } catch {
            status = .failed(describe(error))
            return false
        }
    }

    private func describe(_ error: Error) -> String {
        (error as? UpdateInstaller.Failure)?.message ?? error.localizedDescription
    }
}

/// GitHub redirects downloads to a storage server that must not get the token.
private final class DropTokenOnRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        var request = request
        if request.url?.host != task.originalRequest?.url?.host { request.setValue(nil, forHTTPHeaderField: "Authorization") }
        completionHandler(request)
    }
}
