import Foundation
import KeychainAccess

/// Secrets (GitHub token, Anthropic API key) live in the macOS Keychain.
enum SecureStore {
    private static let keychain = Keychain(service: "com.liquidcode.app").accessibility(.afterFirstUnlock)

    static func get(_ key: String) -> String? {
        try? keychain.get(key)
    }

    static func set(_ value: String?, for key: String) {
        if let value, !value.isEmpty {
            try? keychain.set(value, key: key)
        } else {
            try? keychain.remove(key)
        }
    }

    static let githubToken = "github.token"
    static let anthropicKey = "anthropic.apiKey"
}
