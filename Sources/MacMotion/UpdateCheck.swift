import MotionCore
import SwiftUI

/// Asks GitHub for the latest release. This is the app's only network request,
/// and it happens only when the button is pressed.
struct UpdateCheck: View {
    private enum Status: Equatable {
        case idle, checking, current, failed
        case available(version: String, page: URL)
    }

    private static let latest = URL(string: "https://api.github.com/repos/Hajorda/mac-motion/releases/latest")!
    private static let releases = "https://github.com/Hajorda/mac-motion/releases/"

    let version: String
    @State private var status = Status.idle

    var body: some View {
        VStack(spacing: 6) {
            Button(status == .checking ? "Checking…" : "Check for updates") {
                status = .checking
                Task {
                    let result = await Self.fetch(comparedWith: version)
                    withAnimation(.spring) { status = result }
                }
            }
            .buttonStyle(PressStyle())
            .disabled(status == .checking)
            Group {
                switch status {
                case .idle: Text("Asks GitHub for the latest version number, only when you press it.")
                case .checking: Text(" ")
                case .current: Text("You have the latest version.")
                case .failed: Text("Could not check. Are you online?")
                case let .available(new, page): Link("Version \(new) is available: open the download page", destination: page)
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .transition(.opacity)
        }
    }

    private static func fetch(comparedWith version: String) async -> Status {
        struct Answer: Decodable {
            let tag_name: String
            let html_url: String
        }
        // No cookies or cache, and nothing about this Mac beyond an ordinary request.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: latest, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MacMotion", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return .failed }
        guard Release.isNewer(answer.tag_name, than: version) else { return .current }
        // Only ever open this project's own release pages.
        guard answer.html_url.hasPrefix(releases), let page = URL(string: answer.html_url) else { return .failed }
        let new = answer.tag_name.hasPrefix("v") ? String(answer.tag_name.dropFirst()) : answer.tag_name
        return .available(version: new, page: page)
    }
}
