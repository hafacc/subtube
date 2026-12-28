import CryptoKit
import Foundation
import os
import Security

/// The Google OAuth client the Apple apps sign in with. Public: a client id
/// grants nothing on its own, and an iOS client has no secret.
public enum GoogleClient {
  /// The iOS OAuth client (bundle id `cc.hafa.subtube`), which serves macOS
  /// too. It must be in the same Google Cloud project as the other platforms'
  /// clients, or the Drive app folder won't be shared.
  public static let iOSClientID = "932619996481-sslva839spduo9jbe3tn4ov47cc5gg4q.apps.googleusercontent.com"

  /// The reversed client id, which Google redirects back to.
  public static var redirectScheme: String {
    let prefix = iOSClientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
    return "com.googleusercontent.apps.\(prefix)"
  }

  /// Where Google sends the answer of a sign-in.
  public static var redirectURI: String { "\(redirectScheme):/oauthredirect" }

  /// What the apps ask for: reading YouTube, and the Drive app folder.
  public static let scopes = [
    "https://www.googleapis.com/auth/youtube.readonly",
    "https://www.googleapis.com/auth/drive.appdata",
  ]

  static let authorizationEndpoint = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
  static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!
  static let revokeEndpoint = URL(string: "https://oauth2.googleapis.com/revoke")!
}

/// Why signing in or renewing a token failed.
public enum AuthError: Error, Sendable, Equatable {
  /// Only an interactive sign-in can produce a token.
  case signInRequired
  /// The permissions were declined on Google's page; like closing it.
  case declined
  /// Google's redirect didn't carry what was asked for.
  case invalidCallback(String)
  /// Google's answer to the sign-in held no refresh token.
  case noRefreshToken
  /// The Keychain wouldn't keep the sign-in, with its status.
  case notKept(Int32)
}

/// One interactive sign-in in progress: the URL to open and what checks its
/// answer.
public struct AuthorizationRequest: Sendable {
  /// Google's sign-in page.
  public var url: URL
  /// The scheme of the address Google's page ends on.
  public var callbackScheme: String
  let verifier: String
  let state: String
}

private func base64URL(_ data: Data) -> String {
  data.base64EncodedString()
    .replacingOccurrences(of: "+", with: "-")
    .replacingOccurrences(of: "/", with: "_")
    .replacingOccurrences(of: "=", with: "")
}

private func randomToken(byteCount: Int = 32) -> String {
  var generator = SystemRandomNumberGenerator()
  return base64URL(Data((0..<byteCount).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
}

/// The S256 PKCE challenge for a verifier.
func pkceChallenge(_ verifier: String) -> String {
  base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
}

/// Where the refresh token is remembered between launches.
public protocol RefreshTokenStore: Sendable {
  /// The stored token, or nil when there is none.
  func read() -> String?
  /// Store a token in place of what is there; what is there stays when it throws.
  func write(_ value: String) throws
  /// Remove the stored token.
  func delete()
}

/// A generic-password item in the Keychain.
public struct KeychainItem: RefreshTokenStore {
  /// The item's service name.
  public var service: String
  /// The item's account name.
  public var account: String

  /// The item with this service and account.
  public init(service: String, account: String) {
    self.service = service
    self.account = account
  }

  private var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      // on a Mac too: the login keychain stops handing an item to a build signed anew
      kSecUseDataProtectionKeychain as String: true,
    ]
  }

  /// The stored text, or nil when there is none.
  public func read() -> String? {
    var query = query
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    {
      return String(data: data, encoding: .utf8)
    } else {
      return nil
    }
  }

  /// Store text in place of what is there; throws ``AuthError/notKept(_:)``
  /// when the Keychain refuses.
  public func write(_ value: String) throws {
    let attributes: [String: Any] = [
      kSecValueData as String: Data(value.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
    ]
    var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
    }
    if status != errSecSuccess {
      throw AuthError.notKept(status)
    }
  }

  /// Remove the stored text.
  public func delete() {
    SecItemDelete(query as CFDictionary)
  }
}

/// Google's answer to an interactive sign-in, which nothing else uses until
/// ``GoogleAuth/keep(_:for:)``. As a token source it is good for the few
/// requests that find out whose it is.
public struct NewSignIn: AccessTokenSource {
  let accessToken: String
  let expiresAt: Date
  let refreshToken: String

  /// The access token Google just gave.
  public func validToken() -> String { accessToken }

  /// Always fails: a token this new that is refused won't be helped by another.
  public func refreshedToken() throws -> String { throw GoogleAPIError.tokenExpired }
}

/// The tokens of one account. Once another account is signed in, or none,
/// it throws ``AuthError/signInRequired``.
public struct AccountTokens: AccessTokenSource {
  let auth: GoogleAuth
  let accountId: String

  /// The account's token, good for at least five more minutes.
  public func validToken() async throws -> String {
    try await auth.validToken(for: accountId)
  }

  /// A token minted now for the account.
  public func refreshedToken() async throws -> String {
    try await auth.refreshedToken(for: accountId)
  }
}

/// Google sign-in for the Apple apps: Authorization Code + PKCE against the iOS
/// client, no secret. The refresh token lives in the Keychain; access tokens
/// live only in memory and are re-minted from it silently. Its own tokens are
/// whoever's sign-in is remembered; anything that belongs to an account takes
/// ``tokens(for:)`` instead.
public actor GoogleAuth: AccessTokenSource {
  // Renew a little before expiry so in-flight calls never 401.
  private static let refreshMargin: TimeInterval = 5 * 60

  private let keychain: any RefreshTokenStore
  private let session: URLSession
  private var accessToken: String?
  private var expiresAt = Date.distantPast
  private var renewal: Task<String, Error>?
  /// Whose the remembered sign-in is, once known.
  private var accountId: String?
  /// Goes up when the remembered sign-in is replaced or forgotten, so a
  /// renewal that started before is dropped.
  private var changes = 0

  /// Sign-in kept in `keychain`, talking to Google through `session`.
  public init(
    keychain: any RefreshTokenStore = KeychainItem(service: "cc.hafa.subtube", account: "google-refresh-token"),
    session: URLSession = .shared
  ) {
    self.keychain = keychain
    self.session = session
  }

  /// Whether a sign-in is remembered, so a token can be had without UI.
  public var isSignedIn: Bool { keychain.read() != nil }

  /// Start an interactive sign-in; open `url` in a web authentication session
  /// and hand its callback to ``exchange(callback:request:)``.
  public nonisolated func authorizationRequest() -> AuthorizationRequest {
    let verifier = randomToken()
    let state = randomToken(byteCount: 16)
    var components = URLComponents(
      url: GoogleClient.authorizationEndpoint, resolvingAgainstBaseURL: false)!
    components.queryItems = [
      URLQueryItem(name: "client_id", value: GoogleClient.iOSClientID),
      URLQueryItem(name: "redirect_uri", value: GoogleClient.redirectURI),
      URLQueryItem(name: "response_type", value: "code"),
      URLQueryItem(name: "scope", value: GoogleClient.scopes.joined(separator: " ")),
      URLQueryItem(name: "code_challenge", value: pkceChallenge(verifier)),
      URLQueryItem(name: "code_challenge_method", value: "S256"),
      URLQueryItem(name: "state", value: state),
      // signing out leaves Google's grant in place, so always offer the choice of account
      URLQueryItem(name: "prompt", value: "select_account"),
    ]
    return AuthorizationRequest(
      url: components.url!, callbackScheme: GoogleClient.redirectScheme, verifier: verifier,
      state: state)
  }

  /// Exchange the code in Google's redirect for tokens. The remembered
  /// sign-in stays as it is until ``keep(_:for:)``.
  public func exchange(callback: URL, request: AuthorizationRequest) async throws -> NewSignIn {
    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
    if let error = value("error") {
      throw error == "access_denied" ? AuthError.declined : AuthError.invalidCallback(error)
    }
    guard value("state") == request.state else {
      throw AuthError.invalidCallback("state mismatch")
    }
    guard let code = value("code") else {
      throw AuthError.invalidCallback("no code")
    }
    let response = try await tokenRequest([
      "client_id": GoogleClient.iOSClientID,
      "code": code,
      "code_verifier": request.verifier,
      "grant_type": "authorization_code",
      "redirect_uri": GoogleClient.redirectURI,
    ])
    guard let refreshToken = response.refreshToken else {
      throw AuthError.noRefreshToken
    }
    return NewSignIn(
      accessToken: response.accessToken, expiresAt: response.expiresAt, refreshToken: refreshToken)
  }

  /// Remember a sign-in as `accountId`'s, in place of the one before; that
  /// one stays when the Keychain refuses.
  public func keep(_ signIn: NewSignIn, for accountId: String) throws {
    try keychain.write(signIn.refreshToken)
    self.accountId = accountId
    accessToken = signIn.accessToken
    expiresAt = signIn.expiresAt
    changes += 1
    renewal = nil
  }

  /// Say whose the sign-in remembered from an earlier launch is.
  public func resume(as accountId: String) {
    self.accountId = accountId
  }

  /// The tokens of one account, for everything that reads or writes as it.
  public nonisolated func tokens(for accountId: String) -> AccountTokens {
    AccountTokens(auth: self, accountId: accountId)
  }

  private struct TokenResponse: Decodable {
    var accessToken: String
    var expiresIn: Double
    var refreshToken: String?

    /// When the access token ends, counted from now.
    var expiresAt: Date { Date().addingTimeInterval(expiresIn) }

    enum CodingKeys: String, CodingKey {
      case accessToken = "access_token"
      case expiresIn = "expires_in"
      case refreshToken = "refresh_token"
    }
  }

  private func tokenRequest(_ form: [String: String]) async throws -> TokenResponse {
    let (body, response) = try await session.data(
      for: formRequest(GoogleClient.tokenEndpoint, form))
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    let text = String(decoding: body, as: UTF8.self)
    if status == 400 && text.contains("invalid_grant") {
      // revoked or expired: only a new sign-in helps
      throw AuthError.signInRequired
    }
    guard (200..<300).contains(status) else {
      // worded like any other failed Google request; the body is only logged
      Logger(subsystem: "cc.hafa.subtube", category: "auth")
        .error("token request failed: \(status) \(text, privacy: .public)")
      throw GoogleAPIError.http(status: status, body: text)
    }
    return try JSONDecoder().decode(TokenResponse.self, from: body)
  }

  /// A token good for at least five more minutes, renewed without UI when needed.
  public func validToken() async throws -> String {
    if let accessToken, Date() < expiresAt.addingTimeInterval(-Self.refreshMargin) {
      return accessToken
    } else {
      return try await refreshedToken()
    }
  }

  /// A token minted now from the remembered sign-in; callers that ask at once share one request.
  public func refreshedToken() async throws -> String {
    if let renewal {
      return try await renewal.value
    } else {
      let task = Task { try await self.renew() }
      renewal = task
      defer {
        if renewal == task {
          renewal = nil
        }
      }
      return try await task.value
    }
  }

  fileprivate func validToken(for accountId: String) async throws -> String {
    guard accountId == self.accountId else { throw AuthError.signInRequired }
    return try await validToken()
  }

  fileprivate func refreshedToken(for accountId: String) async throws -> String {
    guard accountId == self.accountId else { throw AuthError.signInRequired }
    return try await refreshedToken()
  }

  private func renew() async throws -> String {
    guard let refreshToken = keychain.read() else {
      throw AuthError.signInRequired
    }
    let startedAfter = changes
    let startedFor = accountId
    let response: TokenResponse
    do {
      response = try await tokenRequest([
        "client_id": GoogleClient.iOSClientID,
        "grant_type": "refresh_token",
        "refresh_token": refreshToken,
      ])
    } catch {
      if changes != startedAfter {
        return try replacedToken(for: startedFor)
      } else if case AuthError.signInRequired = error {
        keychain.delete()
      }
      throw error
    }
    if changes != startedAfter {
      return try replacedToken(for: startedFor)
    } else {
      accessToken = response.accessToken
      expiresAt = response.expiresAt
      return response.accessToken
    }
  }

  /// What a renewal overtaken by a new sign-in answers: that sign-in's
  /// token when it is the same account's.
  private func replacedToken(for startedFor: String?) throws -> String {
    if let accessToken, let startedFor, startedFor == accountId {
      return accessToken
    } else {
      throw AuthError.signInRequired
    }
  }

  /// Forget the sign-in on this device. With `revoke` Google's grant is
  /// withdrawn too, which signs every device out and ends every access token
  /// minted from it; without, other devices stay signed in.
  public func signOut(revoke: Bool) async {
    let refreshToken = keychain.read()
    keychain.delete()
    accessToken = nil
    expiresAt = .distantPast
    accountId = nil
    changes += 1
    renewal = nil
    if revoke, let refreshToken {
      // an unrevoked grant still can't be used here without the deleted refresh token
      _ = try? await session.data(
        for: formRequest(GoogleClient.revokeEndpoint, ["token": refreshToken]))
    }
  }
}

private func formRequest(_ url: URL, _ form: [String: String]) -> URLRequest {
  var allowed = CharacterSet.alphanumerics
  allowed.insert(charactersIn: "-._~")
  var request = URLRequest(url: url)
  request.httpMethod = "POST"
  request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
  request.httpBody = Data(
    form.sorted { $0.key < $1.key }
      .map { key, value in
        "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
      }
      .joined(separator: "&").utf8)
  return request
}
