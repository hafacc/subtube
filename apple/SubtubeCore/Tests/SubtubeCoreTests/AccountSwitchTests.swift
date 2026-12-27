import Foundation
import Testing

@testable import SubtubeCore

/// Google's sign-in and Drive for two accounts, "A" and "B", kept in memory.
/// Codes and tokens name their account and an optional number: "code-A2"
/// gives "refresh-A2" and "access-A2".
private final class FakeGoogle: URLProtocol, @unchecked Sendable {
  struct State {
    /// Each account's app folder: file content by name.
    var folders: [String: [String: Data]] = ["A": [:], "B": [:]]
    /// Path endings that answer 500, for requests as the account.
    var failing: [String: String] = [:]
    /// Refresh tokens and codes that Google no longer takes.
    var revoked = Set<String>()
    /// How long a renewal takes to answer.
    var renewalDelay: TimeInterval = 0
    var renewals = 0
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var state = State()

  static func reset() -> URLSession {
    lock.withLock { state = State() }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [FakeGoogle.self]
    return URLSession(configuration: configuration)
  }

  static func change(_ change: (inout State) -> Void) {
    lock.withLock { change(&state) }
  }

  static var current: State { lock.withLock { state } }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}

  private func body() -> String {
    guard let stream = request.httpBodyStream else {
      return String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
      data.append(buffer, count: count)
    }
    return String(decoding: data, as: UTF8.self)
  }

  /// Only called with the lock held.
  private static func tokenAnswer(_ form: String) -> (Int, String, TimeInterval) {
    let items = URLComponents(string: "?\(form)")?.queryItems ?? []
    let renewed = items.first { $0.name == "refresh_token" }?.value
    let given = renewed ?? items.first { $0.name == "code" }?.value ?? ""
    let delay = renewed == nil ? 0 : state.renewalDelay
    if renewed != nil {
      state.renewals += 1
    }
    if state.revoked.contains(given) {
      return (400, #"{"error": "invalid_grant"}"#, delay)
    } else {
      let owner = given.split(separator: "-").last ?? ""
      return (
        200,
        #"{"access_token": "access-\#(owner)", "refresh_token": "refresh-\#(owner)", "expires_in": 3600}"#,
        delay
      )
    }
  }

  /// Only called with the lock held.
  private static func driveAnswer(_ request: URLRequest, account: String, body: String)
    -> (Int, String)
  {
    let path = request.url!.path
    let folder = state.folders[account] ?? [:]
    func described(_ name: String) -> String {
      let version = folder[name]?.count ?? 0
      return #"{"id": "\#(name)", "name": "\#(name)", "modifiedTime": "\#(version)"}"#
    }
    if let failing = state.failing[account], path.hasSuffix(failing) {
      return (500, "{}")
    } else if path.hasSuffix("/about") {
      return (200, #"{"user": {"displayName": "\#(account)", "permissionId": "id-\#(account)"}}"#)
    } else if request.httpMethod == "POST" {
      let name = body.firstMatch(of: #/"name":"([^"]+)"/#).map { String($0.output.1) } ?? ""
      let content =
        body.components(separatedBy: "\r\n\r\n").last?
        .components(separatedBy: "\r\n--").first ?? ""
      state.folders[account]?[name] = Data(content.utf8)
      return (200, described(name))
    } else if request.httpMethod == "PATCH" {
      let name = request.url!.lastPathComponent
      state.folders[account]?[name] = Data(body.utf8)
      return (200, described(name))
    } else if path.hasSuffix("/files") {
      return (200, #"{"files": [\#(folder.keys.map(described).joined(separator: ","))]}"#)
    } else if let content = folder[request.url!.lastPathComponent] {
      return (200, String(decoding: content, as: UTF8.self))
    } else {
      return (404, "{}")
    }
  }

  override func startLoading() {
    let content = body()
    let token = request.value(forHTTPHeaderField: "Authorization") ?? ""
    let (status, json, delay): (Int, String, TimeInterval) = Self.lock.withLock {
      if request.url!.path == "/token" {
        return Self.tokenAnswer(content)
      } else {
        let account = token.contains("access-A") ? "A" : "B"
        let (status, json) = Self.driveAnswer(request, account: account, body: content)
        return (status, json, 0)
      }
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
      let response = HTTPURLResponse(
        url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(json.utf8))
      client?.urlProtocolDidFinishLoading(self)
    }
  }
}

/// A refresh token kept in memory, so no test touches the Keychain.
private final class MemoryTokenStore: RefreshTokenStore, @unchecked Sendable {
  private let lock = NSLock()
  private var value: String?
  private var refusing = false

  init(_ value: String? = nil) { self.value = value }

  func refuseWrites() { lock.withLock { refusing = true } }
  func read() -> String? { lock.withLock { value } }
  func delete() { lock.withLock { value = nil } }

  func write(_ value: String) throws {
    try lock.withLock {
      if refusing {
        throw AuthError.notKept(-1)
      }
      self.value = value
    }
  }
}

@Suite(.serialized) struct AccountSwitchTests {
  private let session = FakeGoogle.reset()
  private let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("subtube-switch-\(UUID().uuidString)")

  /// Sign in with the account a code names, in the steps `AppModel.signIn` takes.
  @discardableResult
  private func signIn(_ auth: GoogleAuth, code: String) async throws -> IdentifiedAccount {
    let request = auth.authorizationRequest()
    let callback = try #require(
      URL(string: "\(GoogleClient.redirectURI)?state=\(request.state)&code=\(code)"))
    let newSignIn = try await auth.exchange(callback: callback, request: request)
    let identified = try await identifyAccount(
      tokens: newSignIn, directory: directory, deviceId: "here", session: session)
    try await auth.keep(newSignIn, for: identified.account.id)
    return identified
  }

  /// The store of an account's open feed.
  private func openStore(_ auth: GoogleAuth, _ accountId: String) -> SyncStore {
    SyncStore(
      accountId: accountId, tokens: auth.tokens(for: accountId), directory: directory,
      deviceId: "here", session: session)
  }

  /// Account A signed in, its file in Drive, and one edit not uploaded yet.
  private func signedInAsA(_ keychain: MemoryTokenStore) async throws -> (GoogleAuth, SyncStore) {
    let auth = GoogleAuth(keychain: keychain, session: session)
    try await signIn(auth, code: "code-A")
    let store = openStore(auth, "id-A")
    try await store.load()
    await store.setWatched(["uploaded"], watched: true)
    try await store.flush()
    await store.setWatched(["unsent"], watched: true)
    return (auth, store)
  }

  private func watchedInDrive(_ account: String) -> Set<String> {
    let content = FakeGoogle.current.folders[account]?["device-here.json"]
    return Set(content.flatMap(parseDeviceFile)?.watched.keys.map { $0 } ?? [])
  }

  @Test func aFirstSignInIsKept() async throws {
    let keychain = MemoryTokenStore()
    let auth = GoogleAuth(keychain: keychain, session: session)
    let identified = try await signIn(auth, code: "code-A")
    #expect(identified.account.id == "id-A")
    #expect(!identified.isSetUp)
    #expect(keychain.read() == "refresh-A")
    #expect(try await auth.tokens(for: "id-A").validToken() == "access-A")
  }

  @Test func aFirstSignInThatFailsIsNotKept() async throws {
    let keychain = MemoryTokenStore()
    let auth = GoogleAuth(keychain: keychain, session: session)
    FakeGoogle.change { $0.failing["A"] = "/about" }
    await #expect(throws: GoogleAPIError.self) { try await signIn(auth, code: "code-A") }
    #expect(await !auth.isSignedIn)
  }

  @Test(arguments: ["/about", "/files"])
  func aSwitchThatFailsLeavesTheAccountAsItWas(failing: String) async throws {
    let keychain = MemoryTokenStore()
    let (auth, store) = try await signedInAsA(keychain)
    FakeGoogle.change { $0.failing["B"] = failing }
    await #expect(throws: GoogleAPIError.self) { try await signIn(auth, code: "code-B") }

    #expect(keychain.read() == "refresh-A")
    FakeGoogle.change { $0.failing = [:] }
    try? await store.load()
    try? await store.flush()
    #expect(
      await Set(store.watchedEntries(["uploaded", "unsent"]).keys) == ["uploaded", "unsent"])
    #expect(watchedInDrive("A") == ["uploaded", "unsent"])
    #expect(watchedInDrive("B").isEmpty)

    let restarted = GoogleAuth(keychain: keychain, session: session)
    await restarted.resume(as: "id-A")
    #expect(try await restarted.tokens(for: "id-A").validToken() == "access-A")
  }

  @Test func aCodeGoogleRefusesLeavesTheAccountSignedIn() async throws {
    let keychain = MemoryTokenStore()
    let (auth, _) = try await signedInAsA(keychain)
    FakeGoogle.change { $0.revoked = ["code-B"] }
    await #expect(throws: AuthError.signInRequired) { try await signIn(auth, code: "code-B") }
    #expect(keychain.read() == "refresh-A")
  }

  @Test func aKeychainThatRefusesTheSwitchLeavesTheAccountSignedIn() async throws {
    let keychain = MemoryTokenStore()
    let (auth, _) = try await signedInAsA(keychain)
    keychain.refuseWrites()
    await #expect(throws: AuthError.notKept(-1)) { try await signIn(auth, code: "code-B") }
    #expect(keychain.read() == "refresh-A")
    #expect(try await auth.tokens(for: "id-A").validToken() == "access-A")
  }

  @Test func theReplacedAccountsStoreNeverReachesTheNewAccountsDrive() async throws {
    let keychain = MemoryTokenStore()
    let (auth, store) = try await signedInAsA(keychain)
    try await signIn(auth, code: "code-B")

    await #expect(throws: AuthError.signInRequired) { try await store.load() }
    await #expect(throws: AuthError.signInRequired) { try await store.save() }
    #expect(watchedInDrive("B").isEmpty)
    let reopened = openStore(auth, "id-A")
    #expect(
      await Set(reopened.watchedEntries(["uploaded", "unsent"]).keys) == ["uploaded", "unsent"])
    #expect(try await auth.tokens(for: "id-B").validToken() == "access-B")
  }

  @Test(arguments: [false, true])
  func aRenewalOvertakenByASwitchChangesNothing(refused: Bool) async throws {
    let keychain = MemoryTokenStore("refresh-A")
    let auth = GoogleAuth(keychain: keychain, session: session)
    await auth.resume(as: "id-A")
    FakeGoogle.change {
      $0.renewalDelay = 0.5
      $0.revoked = refused ? ["refresh-A"] : []
    }
    let renewal = Task { try await auth.tokens(for: "id-A").refreshedToken() }
    while FakeGoogle.current.renewals == 0 {
      try await Task.sleep(for: .milliseconds(5))
    }
    try await signIn(auth, code: "code-B")
    await #expect(throws: AuthError.signInRequired) { try await renewal.value }
    #expect(keychain.read() == "refresh-B")
    #expect(try await auth.tokens(for: "id-B").validToken() == "access-B")
  }

  @Test func reconnectingAsTheSameAccountKeepsItsStoreWorking() async throws {
    let keychain = MemoryTokenStore()
    let (auth, store) = try await signedInAsA(keychain)
    FakeGoogle.change {
      $0.renewalDelay = 0.5
      $0.revoked = ["refresh-A"]
    }
    let before = FakeGoogle.current.renewals
    let renewal = Task { try await auth.tokens(for: "id-A").refreshedToken() }
    while FakeGoogle.current.renewals == before {
      try await Task.sleep(for: .milliseconds(5))
    }
    try await signIn(auth, code: "code-A2")
    #expect(try await renewal.value == "access-A2")
    #expect(keychain.read() == "refresh-A2")
    try await store.flush()
    #expect(watchedInDrive("A") == ["uploaded", "unsent"])
  }

  @Test func aRenewalThatIsRefusedForgetsTheSignIn() async throws {
    let keychain = MemoryTokenStore("refresh-A")
    let auth = GoogleAuth(keychain: keychain, session: session)
    await auth.resume(as: "id-A")
    FakeGoogle.change { $0.revoked = ["refresh-A"] }
    await #expect(throws: AuthError.signInRequired) {
      try await auth.tokens(for: "id-A").refreshedToken()
    }
    #expect(await !auth.isSignedIn)
  }
}
