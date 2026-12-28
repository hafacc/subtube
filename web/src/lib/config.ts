/*
 * Public client config; safe to commit. The OAuth client id the web app signs
 * in with is the extension's (`OAUTH_CLIENT_ID` in extension/src/background.ts):
 * a client id identifies the app to Google, it grants nothing on its own, and
 * none of these clients has a secret.
 *
 * All of subtube's OAuth clients live in one Google Cloud project (subtube-dev),
 * because a Drive app folder is readable only by clients of the project that
 * wrote it, and every platform has to see the same files.
 */

/** The Chrome Web Store extension's id. */
const storeExtensionId = "gobcnmccpjhlgpnohehgkahhknkfbmfo";

/** The id of the unpacked development build, fixed by the `key` in its manifest. */
const devExtensionId = "dhiidepocengihahncjbhmcnlhmphbhh";

/**
 * The extension's id: the development build's under `bun dev`, which only it
 * answers, and the store's otherwise. `VITE_EXTENSION_ID` (e.g. in
 * web/.env.local) overrides it.
 */
export const extensionId: string =
  import.meta.env.VITE_EXTENSION_ID ||
  (import.meta.env.DEV ? devExtensionId : storeExtensionId);

/** The web OAuth client the extension signs in with; the delete page signs in with it too, by a redirect to itself. */
export const oauthClientId =
  "932619996481-qtf3mtbe40o315ptk6rm7ieuvn61akkm.apps.googleusercontent.com";

/** The privacy policy, a page of its own beside the app (`src/routes/(policy)/privacy`), built with no script; the app shows it in `InfoDialog`. */
export const privacyUrl = "/privacy";

/** The terms of service, a page of its own beside the app (`src/routes/(policy)/terms`), like the privacy policy. */
export const termsUrl = "/terms";

/** The support page, a page of its own beside the app (`src/routes/(policy)/support`), like the privacy policy. */
export const supportUrl = "/support";

/** The page that says what SubTube is and links to every version of it (`src/routes/devices`), built with no script. */
export const devicesUrl = "/devices";

/** Where feedback goes: the project's GitHub issues. */
export const feedbackUrl = "https://github.com/hafacc/subtube/issues";

/** The project's source code on GitHub. */
export const sourceUrl = "https://github.com/hafacc/subtube";

/** Where the "Videos from YouTube" attribution links. */
export const youtubeUrl = "https://www.youtube.com/";

/** The extension's Chrome Web Store page. */
export const chromeWebStoreUrl = `https://chromewebstore.google.com/detail/${storeExtensionId}`;

/** The iPhone and iPad app on the App Store. */
export const appStoreUrl = "https://apps.apple.com/app/id6819027297";

/** The Mac app on the Mac App Store; the same listing as the iPhone app. */
export const macAppStoreUrl = appStoreUrl;

/** The Google Group whose members may test every hafa app's Android beta. */
export const betaGroupUrl = "https://groups.google.com/g/hafa-beta";

/** The Android app's Google Play testing page, where a group member becomes a tester. */
export const betaTestingUrl =
  "https://play.google.com/apps/testing/cc.hafa.subtube";
