import Foundation

/// Unpacks, signs and swaps in a new copy of Islet. Nothing here touches the main thread.
///
/// Builds arrive signed ad hoc, and macOS ties permissions such as sound recording to the exact ad hoc build, so
/// every update would ask for them again. Each copy is therefore signed on this Mac with a certificate made here
/// once, which gives every version the same identity. The certificate never leaves the Mac.
enum UpdateInstaller {
    struct Failure: Error { let message: String }

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Islet", isDirectory: true)
    /// Written once a new copy has started. The swap script puts the old copy back if it never appears.
    static let startedMarker = folder.appendingPathComponent("started")
    private static let staging = folder.appendingPathComponent("Update", isDirectory: true)

    /// Islet only replaces itself inside an Applications folder it can write to. macOS runs a freshly
    /// downloaded app from a read-only copy until it is moved there.
    static var canReplaceItself: Bool {
        let parent = Bundle.main.bundleURL.deletingLastPathComponent().path
        let folders = ["/Applications", NSHomeDirectory() + "/Applications"]
        return folders.contains(parent) && FileManager.default.isWritableFile(atPath: parent)
    }

    // MARK: Preparing a copy

    /// Unpacks a downloaded zip and returns the app, ready to swap in.
    static func prepare(zip: URL, build: Int) throws -> URL {
        try emptyStaging()
        try run("/usr/bin/ditto", "-x", "-k", zip.path, staging.path)
        let app = staging.appendingPathComponent("Islet.app")
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info?["CFBundleVersion"] as? String == String(build) else { throw Failure(message: "The download isn't the expected Islet build.") }
        if let needed = info?["LSMinimumSystemVersion"] as? String, !systemIsAtLeast(needed) {
            throw Failure(message: "The new version needs macOS \(needed) or later.")
        }
        try run("/usr/bin/codesign", "--verify", "--deep", "--strict", app.path)
        // Without the local certificate the update still works; macOS just asks for permissions again.
        do { try sign(app) } catch { log("Could not sign the update: \(error)") }
        try run("/usr/bin/codesign", "--verify", "--deep", "--strict", app.path)
        return app
    }

    /// Copies the running app and signs the copy, or returns nil if this copy already has the local signature.
    static func prepareSignedCopyOfSelf() throws -> URL? {
        let current = Bundle.main.bundleURL
        let details = try run("/usr/bin/codesign", "-dv", current.path)
        guard details.contains("Signature=adhoc") else { return nil }
        try emptyStaging()
        let app = staging.appendingPathComponent("Islet.app")
        try run("/usr/bin/ditto", current.path, app.path)
        // Opening Islet the first time already cleared this copy with macOS.
        try run("/usr/bin/xattr", "-dr", "com.apple.quarantine", app.path)
        try sign(app)
        try run("/usr/bin/codesign", "--verify", "--deep", "--strict", app.path)
        return app
    }

    // MARK: Swapping

    /// Starts a script that waits for Islet to quit, swaps the copies and opens the new one. If that fails or the
    /// new copy doesn't start, the old one stays and `build` is skipped from then on. Quit right after calling this.
    static func swapAfterQuit(to app: URL, build: Int) throws {
        try? FileManager.default.removeItem(at: startedMarker)
        let script = """
        pid=$1 current=$2 new=$3 old=$4 started=$5 build=$6 id=$7
        tries=0
        while kill -0 "$pid" 2>/dev/null; do
            tries=$((tries + 1)); [ $tries -gt 150 ] && exit 1; sleep 0.1
        done
        rm -rf "$old"
        if ! mv "$current" "$old"; then
            defaults write "$id" skippedBuild -int "$build"
            open "$current"; exit 1
        fi
        if mv "$new" "$current"; then
            open "$current"
            tries=0
            while [ $tries -lt 60 ]; do
                [ -e "$started" ] && { rm -rf "$old"; exit 0; }
                tries=$((tries + 1)); sleep 0.5
            done
            pkill -f "^$current/Contents/MacOS/"
            sleep 1
        fi
        defaults write "$id" skippedBuild -int "$build"
        rm -rf "$current"
        mv "$old" "$current"
        open "$current"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "islet-update", String(ProcessInfo.processInfo.processIdentifier),
                             Bundle.main.bundlePath, app.path, folder.appendingPathComponent("Previous.app").path,
                             startedMarker.path, String(build), Bundle.main.bundleIdentifier ?? "app.islet.notch"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    // MARK: Local certificate

    private static func sign(_ app: URL) throws {
        let (keychain, certificate) = try identity()
        // codesign only finds a certificate in a keychain on the user's search list, so ours is listed while signing.
        let listed = try run("/usr/bin/security", "list-keychains", "-d", "user").split(separator: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) }.filter { !$0.isEmpty && $0 != keychain }
        try run("/usr/bin/security", ["list-keychains", "-d", "user", "-s"] + listed + [keychain])
        defer { _ = try? run("/usr/bin/security", ["list-keychains", "-d", "user", "-s"] + listed) }
        for path in [app.appendingPathComponent("Contents/Frameworks/MediaRemoteAdapter.framework").path, app.path] {
            try run("/usr/bin/codesign", "--force", "--timestamp=none", "--sign", certificate, "--keychain", keychain, path)
        }
    }

    /// The keychain holding Islet's certificate and the certificate's fingerprint, made on first use.
    private static func identity() throws -> (keychain: String, certificate: String) {
        let home = folder.appendingPathComponent("Signing", isDirectory: true)
        let keychain = home.appendingPathComponent("islet.keychain-db").path
        let passwordFile = home.appendingPathComponent("password")
        if let password = try? String(contentsOf: passwordFile, encoding: .utf8),
           (try? run("/usr/bin/security", "unlock-keychain", "-p", password, keychain)) != nil,
           let certificate = try? fingerprint(in: keychain) {
            return (keychain, certificate)
        }

        let files = FileManager.default
        _ = try? run("/usr/bin/security", "delete-keychain", keychain)
        try? files.removeItem(at: home)
        try files.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let password = UUID().uuidString
        try writePrivate(password, to: passwordFile)

        let config = home.appendingPathComponent("certificate.cnf"), key = home.appendingPathComponent("key.pem")
        let certificate = home.appendingPathComponent("certificate.pem"), bundle = home.appendingPathComponent("identity.p12")
        defer { for file in [config, key, certificate, bundle] { try? files.removeItem(at: file) } }
        try writePrivate("""
        [req]
        distinguished_name = name
        x509_extensions = usage
        prompt = no
        [name]
        CN = Islet on this Mac
        [usage]
        basicConstraints = critical, CA:false
        keyUsage = critical, digitalSignature
        extendedKeyUsage = critical, codeSigning
        """, to: config)
        try run("/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "7300", "-config", config.path,
                "-keyout", key.path, "-out", certificate.path)
        try run("/usr/bin/openssl", "pkcs12", "-export", "-inkey", key.path, "-in", certificate.path,
                "-out", bundle.path, "-passout", "pass:" + password)
        try run("/usr/bin/security", "create-keychain", "-p", password, keychain)
        try run("/usr/bin/security", "set-keychain-settings", keychain)
        try run("/usr/bin/security", "unlock-keychain", "-p", password, keychain)
        try run("/usr/bin/security", "import", bundle.path, "-k", keychain, "-P", password, "-T", "/usr/bin/codesign")
        try run("/usr/bin/security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", password, keychain)
        return (keychain, try fingerprint(in: keychain))
    }

    private static func fingerprint(in keychain: String) throws -> String {
        // Not "-v": the certificate is deliberately not trusted for anything on this Mac.
        let list = try run("/usr/bin/security", "find-identity", "-p", "codesigning", keychain)
        guard let match = list.range(of: "[0-9A-F]{40}", options: .regularExpression) else {
            throw Failure(message: "No signing certificate was found.")
        }
        return String(list[match])
    }

    // MARK: Helpers

    /// Keeps the last problem in update.log, next to the staged update.
    static func log(_ text: String) {
        try? "\(Date()) \(text)\n".write(to: folder.appendingPathComponent("update.log"), atomically: true, encoding: .utf8)
    }

    static func writePrivate(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        guard FileManager.default.createFile(atPath: file.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw Failure(message: "Could not write to \(file.deletingLastPathComponent().path).")
        }
    }

    private static func emptyStaging() throws {
        try? FileManager.default.removeItem(at: staging)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    }

    private static func systemIsAtLeast(_ version: String) -> Bool {
        let parts = version.split(separator: ".").compactMap { Int($0) } + [0, 0, 0]
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2]))
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: String...) throws -> String { try run(tool, arguments) }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure(message: "\((tool as NSString).lastPathComponent) failed: \(output.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return output
    }
}
