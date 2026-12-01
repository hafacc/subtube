import { sourceUrl } from "./config";

/** The site's address, with no trailing slash. */
export const siteUrl = "https://subtube.hafa.cc";

/** The app's name. */
export const siteName = "SubTube";

/** The landing page's title, which search results and link previews show. */
export const siteTitle = "SubTube: your YouTube subscriptions, with filters";

/** What the site is, for search results and link previews. */
export const siteDescription =
  "New videos from the YouTube channels you subscribe to, with per-channel filters and watched state synced through your Google Drive. No recommendations. On the web in desktop Chrome, and on Mac, iPhone, iPad and Android.";

/** The link-preview picture, 1200 by 630. */
export const ogImage = {
  url: `${siteUrl}/og.png`,
  width: 1200,
  height: 630,
  alt: "SubTube: your subscriptions, your filters, no algorithm",
} as const;

/** A page's absolute address; Pages serves `privacy.html` at `/privacy`, with no trailing slash. */
export function pageUrl(path: string): string {
  return `${siteUrl}/${path}`;
}

/** The title a page shows beyond the site: its own, with the app's name added when it lacks it. */
export function fullTitle(title: string): string {
  return title.includes(siteName) ? title : `${title} · ${siteName}`;
}

/** What the landing page tells search engines the app is. */
export const siteJsonLd = {
  "@context": "https://schema.org",
  "@type": "WebApplication",
  name: siteName,
  url: pageUrl(""),
  description: siteDescription,
  applicationCategory: "MultimediaApplication",
  operatingSystem: "Windows, macOS, Linux, ChromeOS",
  browserRequirements: "Requires JavaScript and desktop Chrome",
  isAccessibleForFree: true,
  offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
  image: ogImage.url,
  sameAs: [sourceUrl],
  license: `${sourceUrl}/blob/main/LICENSE`,
} as const;
