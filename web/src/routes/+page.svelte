<script lang="ts">
  import { browser } from "$app/env";
  import { asset } from "$app/paths";
  import App from "../App.svelte";
  import PageHead from "../components/PageHead.svelte";
  import { betaGroupUrl, betaTestingUrl } from "../lib/config";
  import { siteDescription, siteName, siteTitle } from "../lib/site";
</script>

<PageHead path="" title={siteTitle} description={siteDescription} jsonLd />
<svelte:head>
  <link rel="manifest" href={asset("manifest.webmanifest")}>
</svelte:head>

<!-- the app reads the browser as it starts, so the built page holds none of it -->
{#if browser}
  <App />
{:else}
  <!-- what a browser without script, or a crawler, reads; the app replaces it as it starts -->
  <noscript>
    <main class="landing">
      <h1>{siteName}</h1>
      <p>{siteDescription}</p>
      <p>SubTube needs JavaScript to run.</p>
      <!-- where the "Android beta" link lands without script; with it, BetaDialog opens instead -->
      <p id="beta">
        Android beta: join the <a href={betaGroupUrl}>hafa-beta Google Group</a>
        with the Google account you use on Google Play, then open
        <a href={betaTestingUrl}>SubTube's testing page on Google Play</a> and
        tap "Become a tester".
      </p>
      <p>
        <a href="/privacy">Privacy policy</a> · <a href="/terms">Terms</a> ·
        <a href="/support">Support</a> ·
        <a href="/#beta">Android beta</a> ·
        <a href="/devices">Other devices</a>
      </p>
    </main>
  </noscript>
{/if}

<style>
  .landing {
    max-width: 65ch;
    margin: 0 auto;
    padding: 40px 24px 80px;
    line-height: 1.6;
  }

  .landing a {
    color: var(--gold);
  }
</style>
