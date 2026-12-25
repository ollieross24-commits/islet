import Foundation

/// A published build of Islet, read from GitHub's answer about a release.
public struct Release: Equatable {
    public let build: Int
    /// GitHub's API address for the zip, which also works for a private repository.
    public let zip: URL
    public let sha256: String?

    public init?(json: Data) {
        struct Answer: Decodable {
            struct Asset: Decodable {
                let name: String
                let url: URL
                let digest: String?
            }
            let name: String?
            let assets: [Asset]
        }
        // The build workflow names each release "Islet <tag> build <number>".
        guard let answer = try? JSONDecoder().decode(Answer.self, from: json),
              let words = answer.name?.split(separator: " "), words.count >= 2, words[words.count - 2] == "build",
              let build = Int(words[words.count - 1]),
              let asset = answer.assets.first(where: { $0.name == "Islet.zip" }) else { return nil }
        self.build = build
        zip = asset.url
        let prefix = "sha256:"
        sha256 = asset.digest.flatMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)).lowercased() : nil }
    }
}
