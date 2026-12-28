import AuthenticationServices
import Foundation
import Observation
import SubtubeCore
import SwiftUI

/// Who is signed in, the feed that belongs to them, and the app-wide settings.
@MainActor @Observable
final class AppModel {
  enum Phase {
    /// Looking for a remembered sign-in.
    case checking
    case signedOut
    case signedIn(FeedModel)
  }

  private static let accountKey = "subtube.account"
  /// Set by earlier versions once any account finished the first run here.
  private static let introSeenKey = "subtube.onboarded"
  private static let themeKey = "subtube.theme"
  private static let perAccountKey = "subtube.onboarded.perAccount"

  let auth = GoogleAuth()
  private(set) var phase: Phase = .checking
  private(set) var signingIn = false
  private(set) var error: String?
  private(set) var deletingProfile = false
  /// Why the last Delete Profile didn't happen.
  private(set) var deleteError: String?

  /// Whether the signed-in account finished the first run on this device.
  private(set) var onboarded = false

  var theme: Theme = AppModel.startingTheme {
    didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.themeKey) }
  }

  /// The saved theme; a debug build's `-theme:<light|dark>` goes before it
  /// and is not saved.
  private static var startingTheme: Theme {
    #if DEBUG
      if let asked = debugArgument("theme").flatMap(Theme.init(rawValue:)) {
        return asked
      }
    #endif
    return Theme(rawValue: UserDefaults.standard.string(forKey: themeKey) ?? "") ?? .system
  }

  /// The signed-in account's feed, or nil.
  var feed: FeedModel? {
    if case .signedIn(let feed) = phase {
      return feed
    } else {
      return nil
    }
  }

  /// Restore a remembered sign-in without UI.
  func start() async {
    guard case .checking = phase else { return }
    #if DEBUG
      if CommandLine.arguments.contains("-demo") {
        onboarded = !CommandLine.arguments.contains("-nux")
        if CommandLine.arguments.contains("-signedOut") {
          phase = .signedOut
        } else {
          let feed = FeedModel.demo(auth: auth)
          phase = .signedIn(feed)
          if let channelId = debugArgument("select") {
            feed.selectedChannel = channelId
          }
          if CommandLine.arguments.contains("-play") {
            feed.demoPlay(videoId: debugArgument("video"))
          }
        }
        return
      }
    #endif
    guard await auth.isSignedIn else {
      phase = .signedOut
      return
    }
    do {
      if let saved = UserDefaults.standard.data(forKey: Self.accountKey),
        let account = await keptAccount(saved)
      {
        // the mark was one per device before it was kept per account
        if UserDefaults.standard.bool(forKey: Self.introSeenKey),
          !UserDefaults.standard.bool(forKey: Self.perAccountKey)
        {
          markOnboarded(account.id)
        }
        UserDefaults.standard.set(true, forKey: Self.perAccountKey)
        await auth.resume(as: account.id)
        var isSetUp = UserDefaults.standard.bool(forKey: onboardedKey(account.id))
        if !isSetUp {
          isSetUp = try await isSetUpElsewhere(
            tokens: auth.tokens(for: account.id), deviceId: deviceId())
        }
        open(account, isSetUp: isSetUp)
      } else {
        let identified = try await identifyAccount(
          tokens: auth, directory: FeedModel.storeDirectory, deviceId: deviceId())
        await auth.resume(as: identified.account.id)
        open(identified)
      }
    } catch {
      self.error = Strings.message(for: error, signedOut: Strings.signInAgain)
      phase = .signedOut
    }
  }

  /// Sign in interactively; says whether someone is now signed in.
  /// `authenticate` opens Google's page and returns the redirect it ends on.
  @discardableResult
  func signIn(authenticate: (URL, String) async throws -> URL) async -> Bool {
    signingIn = true
    error = nil
    defer { signingIn = false }
    do {
      let request = auth.authorizationRequest()
      let callback = try await authenticate(request.url, request.callbackScheme)
      let newSignIn = try await auth.exchange(callback: callback, request: request)
      // everything that can fail is asked first: until then whoever is signed in stays so
      let identified = try await identifyAccount(
        tokens: newSignIn, directory: FeedModel.storeDirectory, deviceId: deviceId())
      if let feed, feed.account.id != identified.account.id {
        // upload the leaving account's edits while its tokens still work
        await feed.leftForeground()
      }
      try await keep(newSignIn, for: identified.account)
      open(identified)
      return true
    } catch ASWebAuthenticationSessionError.canceledLogin {
      // closing Google's page is not an error
      return false
    } catch {
      appLog.error("sign-in failed: \(String(describing: error), privacy: .public)")
      self.error = Strings.message(for: error, signedOut: Strings.signInAgain)
      if let message = self.error {
        feed?.reconnectFailed(message)
      }
      return false
    }
  }

  /// The account a start finds kept. One kept by an earlier version, under
  /// its YouTube channel, is filed under its Google id with everything kept
  /// for it; until Drive says which id that is, it stays where it was.
  private func keptAccount(_ saved: Data) async -> Account? {
    if let account = try? JSONDecoder().decode(Account.self, from: saved) {
      return account
    } else if let old = try? JSONDecoder().decode(ChannelSummary.self, from: saved) {
      if let account = try? await driveAccount(tokens: auth) {
        moveAccountEntries(from: old.channelId, to: account.id, directory: FeedModel.storeDirectory)
        keep(account)
        return account
      } else {
        return Account(
          id: old.channelId, name: old.title, photo: old.thumbnail.isEmpty ? nil : old.thumbnail)
      }
    } else {
      return nil
    }
  }

  private func keep(_ account: Account) {
    UserDefaults.standard.set(try? JSONEncoder().encode(account), forKey: Self.accountKey)
  }

  /// Remember a sign-in in place of the one before, and forget that one's
  /// account; `open` keeps the new one.
  private func keep(_ newSignIn: NewSignIn, for account: Account) async throws {
    let defaults = UserDefaults.standard
    let before = defaults.data(forKey: Self.accountKey)
    // if the app ends halfway, the next start finds no account and asks Drive whose tokens these are
    defaults.removeObject(forKey: Self.accountKey)
    do {
      try await auth.keep(newSignIn, for: account.id)
    } catch {
      defaults.set(before, forKey: Self.accountKey)
      throw error
    }
  }

  /// Open an account whose sign-in is remembered, filing what an earlier
  /// version kept for it under its id.
  private func open(_ identified: IdentifiedAccount) {
    let account = identified.account
    if let oldId = identified.oldId {
      moveAccountEntries(from: oldId, to: account.id, directory: FeedModel.storeDirectory)
    }
    keep(account)
    open(account, isSetUp: identified.isSetUp)
  }

  /// Show an account's feed, or setup when that isn't finished.
  private func open(_ account: Account, isSetUp: Bool) {
    if isSetUp {
      markOnboarded(account.id)
    }
    onboarded = isSetUp
    if let feed, feed.account.id == account.id {
      feed.reconnected(items: isSetUp)
    } else {
      feed?.player = nil
      phase = .signedIn(makeFeed(account))
    }
  }

  private func makeFeed(_ account: Account) -> FeedModel {
    let feed = FeedModel(account: account, auth: auth)
    feed.onProfileDeleted = { [weak self, weak feed] in
      if let feed {
        self?.profileDeletedElsewhere(feed)
      }
    }
    return feed
  }

  /// The profile is gone from Drive: start setup again, still signed in,
  /// unless another device has set the account up again meanwhile.
  private func profileDeletedElsewhere(_ deleted: FeedModel) {
    guard !deletingProfile, feed === deleted else { return }
    let account = deleted.account
    setOnboarded(false, account.id)
    deleted.player = nil
    Task {
      // a failed check leaves setup showing, which asks again at sign-in
      let tokens = auth.tokens(for: account.id)
      let elsewhere = (try? await isSetUpElsewhere(tokens: tokens, deviceId: deviceId())) ?? false
      if feed === deleted, !deletingProfile {
        if elsewhere {
          setOnboarded(true, account.id)
        }
        phase = .signedIn(makeFeed(account))
      }
    }
  }

  /// Delete the profile everywhere, then sign out to the first setup screen.
  func deleteProfile() async {
    guard let feed, !deletingProfile else { return }
    deletingProfile = true
    deleteError = nil
    defer { deletingProfile = false }
    do {
      try await feed.deleteProfile()
    } catch {
      appLog.error("delete profile failed: \(String(describing: error), privacy: .public)")
      deleteError = Strings.deleteProfileFailed
      return
    }
    let accountId = feed.account.id
    await signOut(revoke: true)
    UserDefaults.standard.removeObject(forKey: onboardedKey(accountId))
  }

  private func markOnboarded(_ accountId: String) {
    UserDefaults.standard.set(true, forKey: onboardedKey(accountId))
  }

  private func setOnboarded(_ value: Bool, _ accountId: String) {
    onboarded = value
    if value {
      markOnboarded(accountId)
    } else {
      UserDefaults.standard.removeObject(forKey: onboardedKey(accountId))
    }
  }

  func finishOnboarding() {
    if let feed {
      setOnboarded(true, feed.account.id)
    }
  }

  /// Upload what is unsent and forget the account on this device. Google's
  /// grant stays, so other devices stay signed in, unless `revoke` is set,
  /// as Delete Profile does.
  func signOut(revoke: Bool = false) async {
    let leaving = feed
    // off the main screen at once; the upload and Google's answer can take a while
    phase = .signedOut
    onboarded = false
    if let leaving {
      // save what is playing and upload unsaved edits while the token still works
      leaving.player = nil
      await leaving.flush()
    }
    await auth.signOut(revoke: revoke)
    UserDefaults.standard.removeObject(forKey: Self.accountKey)
  }
}

/// Starts Google's sign-in in a web authentication session.
struct SignInButton<Label: View>: View {
  let app: AppModel
  /// Called once someone is signed in.
  var onSignedIn: () -> Void = {}
  @ViewBuilder let label: Label
  @Environment(\.webAuthenticationSession) private var webAuthenticationSession

  var body: some View {
    Button {
      Task {
        let signedIn = await app.signIn { url, scheme in
          try await webAuthenticationSession.authenticate(
            using: url, callbackURLScheme: scheme, preferredBrowserSession: .shared)
        }
        if signedIn {
          onSignedIn()
        }
      }
    } label: {
      label
    }
    .disabled(app.signingIn)
  }
}

/// Google's own "Sign in with Google" button: its four-colour mark on a
/// neutral fill, white in light and near-black in dark, as Google's sign-in
/// branding asks. Every place that offers the sign-in uses it.
struct GoogleSignInButton: View {
  let app: AppModel
  var fullWidth = false
  /// Called once someone is signed in.
  var onSignedIn: () -> Void = {}

  var body: some View {
    SignInButton(app: app, onSignedIn: onSignedIn) {
      HStack(spacing: 12) {
        if app.signingIn {
          ProgressView().controlSize(.small).frame(width: 18, height: 18)
        } else {
          Image("GoogleG")
            .resizable()
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
        }
        Text(Strings.signIn)
      }
    }
    .buttonStyle(GoogleButtonStyle(fullWidth: fullWidth))
  }
}

/// The neutral box of Google's sign-in button, sized like the app's main button.
private struct GoogleButtonStyle: ButtonStyle {
  var fullWidth = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.colorScheme) private var colorScheme

  // Google's light and dark button colours
  private var fill: Color {
    colorScheme == .dark
      ? Color(red: 0x13 / 255, green: 0x13 / 255, blue: 0x14 / 255) : .white
  }

  private var stroke: Color {
    colorScheme == .dark
      ? Color(red: 0x8E / 255, green: 0x91 / 255, blue: 0x8F / 255)
      : Color(red: 0x74 / 255, green: 0x77 / 255, blue: 0x75 / 255)
  }

  private var text: Color {
    colorScheme == .dark
      ? Color(red: 0xE3 / 255, green: 0xE3 / 255, blue: 0xE3 / 255)
      : Color(red: 0x1F / 255, green: 0x1F / 255, blue: 0x1F / 255)
  }

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: fullWidth ? 25 : 6, style: .continuous)
    configuration.label
      .font(fullWidth ? .headline.weight(.medium) : .body.weight(.medium))
      .foregroundStyle(text)
      .padding(.horizontal, 12)
      .frame(maxWidth: fullWidth ? .infinity : nil)
      .frame(minHeight: fullWidth ? 50 : 40)
      .background(fill, in: shape)
      .overlay { shape.strokeBorder(stroke, lineWidth: 1) }
      .opacity(configuration.isPressed ? 0.8 : (isEnabled ? 1 : 0.5))
      .contentShape(Rectangle())
  }
}
