<script lang="ts">
  import { asset, resolve } from "$app/paths";
  import Icon from "../../components/Icon.svelte";
  import Logo from "../../components/Logo.svelte";
  import PageHead from "../../components/PageHead.svelte";
  import { betaHash } from "../../lib/beta.svelte";
  import {
    appStoreUrl,
    chromeWebStoreUrl,
    feedbackUrl,
    macAppStoreUrl,
    privacyUrl,
    sourceUrl,
    supportUrl,
    termsUrl,
  } from "../../lib/config";
</script>

<PageHead
  path="devices"
  title="SubTube for iPhone, iPad, Mac, Chrome and Android"
  description="YouTube, with only the channels you subscribe to. Get SubTube for iPhone, iPad and Mac, use it in Chrome on a computer, or join the Android beta."
/>

<div class="page">
  <header>
    <a class="wordmark" href={resolve("/")}><Logo hull={28.8} /> SubTube</a>
  </header>
  <main>
    <div class="hero">
      <div class="words">
        <h1>YouTube, with only the channels you subscribe to</h1>
        <p class="lead">
          SubTube shows the latest videos from your subscriptions, filtered
          channel by channel. No algorithm, no recommendations, no comments.
        </p>
      </div>
      <img src={asset("icon.svg")} alt="">
    </div>
    <p class="sync">
      Sign in with the same Google account and your channels, filters and what
      you've watched come with you.
    </p>
    <div class="tiles">
      <section>
        <Icon name="phone" size={30} strokeWidth={1.75} color="var(--gold)" />
        <h2>iPhone and iPad</h2>
        <p>Runs on iPad as its iPhone app.</p>
        <a class="button-primary" href={appStoreUrl}>Get on the App Store</a>
      </section>
      <section>
        <Icon name="laptop" size={30} strokeWidth={1.75} color="var(--gold)" />
        <h2>Mac</h2>
        <p>An app of its own, for when you don't use Chrome.</p>
        <a class="button-primary" href={macAppStoreUrl}>Get on the App Store</a>
      </section>
      <section>
        <Icon name="browser" size={30} strokeWidth={1.75} color="var(--gold)" />
        <h2>Chrome on a computer</h2>
        <p>
          At subtube.hafa.cc, with the
          <a href={chromeWebStoreUrl}>SubTube extension</a>.
        </p>
        <a class="button-primary" href={resolve("/")}>Open in Chrome</a>
      </section>
      <section>
        <Icon name="phone" size={30} strokeWidth={1.75} color="var(--gold)" />
        <h2>Android</h2>
        <p>In a beta on Google Play that anyone can join.</p>
        <a class="button-primary" href={resolve("/") + betaHash}
          >Join the beta</a
        >
      </section>
    </div>
  </main>
  <footer>
    <a href={privacyUrl}>Privacy policy</a>
    <a href={termsUrl}>Terms</a>
    <a href={supportUrl}>Support</a>
    <a href={feedbackUrl} target="_blank" rel="noopener noreferrer">Feedback</a>
    <a href={sourceUrl} target="_blank" rel="noopener noreferrer"
      >Source code</a
    >
  </footer>
</div>

<style>
  .page {
    max-width: 1120px;
    margin: 0 auto;
    padding: 40px 24px;
  }

  .wordmark {
    width: fit-content;
    display: flex;
    align-items: center;
    gap: 10px;
    font-size: 30px;
    line-height: 36px;
    font-weight: 700;
    color: var(--text);
    text-decoration: none;
  }

  .hero {
    display: flex;
    align-items: center;
    gap: 48px;
    margin: 48px 0;
  }

  .hero img {
    flex-shrink: 0;
    width: clamp(180px, 24vw, 260px);
  }

  .words {
    flex: 1;
    min-width: 0;
  }

  h1 {
    margin: 0;
    font-size: clamp(36px, 5vw, 60px);
    line-height: 1.08;
    letter-spacing: -0.02em;
    font-weight: 700;
    text-wrap: balance;
  }

  .lead {
    max-width: 56ch;
    margin: 18px 0 0;
    font-size: 19px;
    line-height: 29px;
    color: var(--text-secondary);
  }

  .sync {
    margin: 0 0 18px;
    font-size: 17px;
    line-height: 25px;
  }

  .tiles {
    display: grid;
    grid-template-columns: repeat(4, 1fr);
    gap: 16px;
  }

  section {
    min-width: 0;
    display: flex;
    flex-direction: column;
    padding: 24px;
    border-radius: 16px;
    background: var(--surface);
  }

  h2 {
    margin: 16px 0 0;
    font-size: 18px;
    line-height: 24px;
    font-weight: 700;
  }

  section p {
    flex: 1;
    margin: 8px 0 20px;
    font-size: 15px;
    line-height: 22px;
    color: var(--text-secondary);
  }

  .button-primary {
    min-height: 44px;
    padding: 0 12px;
    border-radius: 22px;
    font-size: 15px;
    text-align: center;
  }

  footer {
    display: flex;
    flex-wrap: wrap;
    gap: 4px 12px;
    margin-top: 48px;
    padding-top: 16px;
    border-top: 1px solid var(--border);
    font-size: 13px;
    line-height: 19px;
  }

  @media (max-width: 1040px) {
    .tiles {
      grid-template-columns: repeat(2, 1fr);
    }
  }

  @media (max-width: 640px) {
    .hero {
      flex-direction: column-reverse;
      align-items: stretch;
      gap: 24px;
    }

    .hero img {
      width: 130px;
      align-self: center;
    }

    .tiles {
      grid-template-columns: 1fr;
    }
  }
</style>
