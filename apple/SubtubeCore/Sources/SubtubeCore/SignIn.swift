import Foundation

/// The account a sign-in turned out to be for, and how to open it here.
public struct IdentifiedAccount: Sendable, Hashable {
  /// The account the tokens belong to.
  public let account: Account
  /// The YouTube channel id an earlier version filed the account's entries
  /// under on this device; nil when there are none.
  public let oldId: String?
  /// Whether setup was finished, here or on another device.
  public let isSetUp: Bool
}

extension AccessTokenSource {
  /// Run `work` with a valid token, renewing it once if Google refuses it.
  func withToken<Result: Sendable>(
    _ work: @Sendable (String) async throws -> Result
  ) async throws -> Result {
    do {
      return try await work(try await validToken())
    } catch GoogleAPIError.tokenExpired {
      return try await work(try await refreshedToken())
    }
  }
}

/// The Google account `tokens` belong to, as Drive reports it.
public func driveAccount(
  tokens: any AccessTokenSource, session: URLSession = .shared
) async throws -> Account {
  let user = try await tokens.withToken { token in
    try await DriveClient(accessToken: token, session: session).about()
  }
  guard let account = Account(user) else {
    throw GoogleAPIError.http(status: 200, body: "Drive gave no id for the account")
  }
  return account
}

/// Whether the account's Drive app folder holds another device's file;
/// this device's own, written by a setup not finished here, doesn't count.
public func isSetUpElsewhere(
  tokens: any AccessTokenSource, deviceId: String, session: URLSession = .shared
) async throws -> Bool {
  let files = try await tokens.withToken { token in
    try await DriveClient(accessToken: token, session: session).listAppFiles()
  }
  return setUpElsewhere(files.map(\.name), ownName: "device-\(deviceId).json")
}

/// Ask Google everything that opening the account behind `tokens` needs.
/// Nothing on the device changes, so a failure leaves whoever is signed in
/// as they were.
public func identifyAccount(
  tokens: any AccessTokenSource, defaults: UserDefaults = .standard, directory: URL,
  deviceId: String, session: URLSession = .shared
) async throws -> IdentifiedAccount {
  let account = try await driveAccount(tokens: tokens, session: session)
  let oldIds = oldAccountIds(defaults: defaults, directory: directory)
  var oldId: String?
  if !oldIds.isEmpty {
    // a sign-in goes on whatever YouTube answers
    let channelId = try? await tokens.withToken { token in
      try await YouTubeClient(accessToken: token, session: session).ownChannelId()
    }
    oldId = channelId.flatMap { oldIds.contains($0) ? $0 : nil }
  }
  let finishedHere = [account.id, oldId].compactMap(\.self)
    .contains { defaults.bool(forKey: onboardedKey($0)) }
  let isSetUp: Bool =
    if finishedHere {
      true
    } else {
      try await isSetUpElsewhere(tokens: tokens, deviceId: deviceId, session: session)
    }
  return IdentifiedAccount(account: account, oldId: oldId, isSetUp: isSetUp)
}
