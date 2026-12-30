import SwiftUI
import AppKit

struct GitHubUser: Codable, Equatable {
    let login: String
    let id: Int
    let name: String?
    let email: String?
    let avatar_url: String?
}

struct GitHubRepo: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let full_name: String
    let `private`: Bool
    let clone_url: String
    let html_url: String
    let description: String?
    let updated_at: String?
    let language: String?
    var fullName: String { full_name }
    var cloneURL: String { clone_url }
}

struct DeviceCodeSession: Equatable {
    let userCode: String
    let verificationURL: URL
    let expiresAt: Date
}

enum GitHubError: LocalizedError {
    case missingClientID
    case http(Int, String)
    case denied
    case expired
    case invalidToken

    var errorDescription: String? {
        switch self {
        case .missingClientID: "Add your GitHub OAuth App Client ID first."
        case .http(let code, let msg): "GitHub returned \(code): \(msg)"
        case .denied: "Sign-in was cancelled on GitHub."
        case .expired: "The sign-in code expired. Try again."
        case .invalidToken: "That token was rejected by GitHub."
        }
    }
}

/// GitHub sign-in via the OAuth device flow (or a personal access token).
@MainActor
final class GitHubAuth: ObservableObject {
    static let shared = GitHubAuth()

    @Published private(set) var token: String?
    @Published private(set) var user: GitHubUser?
    @Published private(set) var deviceSession: DeviceCodeSession?
    @Published private(set) var isWorking = false
    @Published var errorMessage: String?

    private var pollTask: Task<Void, Never>?
    static let scopes = "repo read:user user:email workflow"

    var isSignedIn: Bool { token != nil }

    private init() {
        token = SecureStore.get(SecureStore.githubToken)
        if let data = UserDefaults.standard.data(forKey: "github.user") {
            user = try? JSONDecoder().decode(GitHubUser.self, from: data)
        }
        if token != nil { Task { try? await loadUser() } }
    }

    // MARK: Device flow

    func startDeviceFlow() {
        let clientID = AppSettings.shared.githubClientID.trimmingCharacters(in: .whitespaces)
        guard !clientID.isEmpty else { errorMessage = GitHubError.missingClientID.localizedDescription; return }
        errorMessage = nil
        isWorking = true
        pollTask?.cancel()
        pollTask = Task {
            defer { isWorking = false }
            do {
                let start = try await postForm("https://github.com/login/device/code", ["client_id": clientID, "scope": GitHubAuth.scopes])
                guard let deviceCode = start["device_code"] as? String,
                      let userCode = start["user_code"] as? String,
                      let uri = (start["verification_uri"] as? String).flatMap(URL.init(string:)) else {
                    throw GitHubError.http(0, (start["error_description"] as? String) ?? "Unexpected response. Is device flow enabled for this OAuth app?")
                }
                var interval = (start["interval"] as? Int) ?? 5
                let expires = Date().addingTimeInterval(TimeInterval((start["expires_in"] as? Int) ?? 900))
                deviceSession = DeviceCodeSession(userCode: userCode, verificationURL: uri, expiresAt: expires)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(userCode, forType: .string)
                NSWorkspace.shared.open(uri)

                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(interval))
                    if Date() > expires { throw GitHubError.expired }
                    let r = try await postForm("https://github.com/login/oauth/access_token", [
                        "client_id": clientID,
                        "device_code": deviceCode,
                        "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                    ])
                    if let access = r["access_token"] as? String {
                        try await finishSignIn(token: access)
                        return
                    }
                    switch r["error"] as? String {
                    case "authorization_pending": continue
                    case "slow_down": interval += 5
                    case "expired_token": throw GitHubError.expired
                    case "access_denied": throw GitHubError.denied
                    default: throw GitHubError.http(0, (r["error_description"] as? String) ?? "Unknown error")
                    }
                }
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
            deviceSession = nil
        }
    }

    func cancelDeviceFlow() {
        pollTask?.cancel()
        deviceSession = nil
        isWorking = false
    }

    func signIn(personalAccessToken: String) {
        let t = personalAccessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            do { try await finishSignIn(token: t) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func finishSignIn(token newToken: String) async throws {
        let previous = token
        token = newToken
        do {
            try await loadUser()
        } catch {
            token = previous
            throw GitHubError.invalidToken
        }
        SecureStore.set(newToken, for: SecureStore.githubToken)
        deviceSession = nil
        Workspace.shared.showGitHubLogin = false
        Workspace.shared.toastMessage("Signed in to GitHub as \(user?.login ?? "")")
        Workspace.shared.git.refresh()
    }

    func signOut() {
        token = nil
        user = nil
        SecureStore.set(nil, for: SecureStore.githubToken)
        UserDefaults.standard.removeObject(forKey: "github.user")
    }

    // MARK: API

    func loadUser() async throws {
        let data = try await api("GET", "/user")
        let u = try JSONDecoder().decode(GitHubUser.self, from: data)
        user = u
        UserDefaults.standard.set(try? JSONEncoder().encode(u), forKey: "github.user")
    }

    func commitIdentity() async -> (name: String, email: String)? {
        guard let user else { return nil }
        var email = user.email
        if email == nil, let data = try? await api("GET", "/user/emails"),
           let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            email = list.first { ($0["primary"] as? Bool) == true }?["email"] as? String
        }
        return (user.name ?? user.login, email ?? "\(user.id)+\(user.login)@users.noreply.github.com")
    }

    func repositories() async throws -> [GitHubRepo] {
        let data = try await api("GET", "/user/repos?per_page=100&sort=updated&affiliation=owner,collaborator,organization_member")
        return try JSONDecoder().decode([GitHubRepo].self, from: data)
    }

    func createRepository(name: String, isPrivate: Bool, description: String) async throws -> GitHubRepo {
        let body: [String: Any] = ["name": name, "private": isPrivate, "description": description, "auto_init": false]
        let data = try await api("POST", "/user/repos", body: body)
        return try JSONDecoder().decode(GitHubRepo.self, from: data)
    }

    private func api(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Data {
        var req = URLRequest(url: URL(string: "https://api.github.com" + path)!)
        req.httpMethod = method
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("LiquidCode", forHTTPHeaderField: "User-Agent")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw GitHubError.http(code, msg ?? HTTPURLResponse.localizedString(forStatusCode: code))
        }
        return data
    }

    private func postForm(_ url: String, _ params: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var comps = URLComponents()
        comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubError.http(code, String(decoding: data.prefix(200), as: UTF8.self))
        }
        return obj
    }
}
