<!-- @component
How to join the Android beta, over the page; opened by `betaDialog` or the `#beta` address.
-->
<script lang="ts">
  import { Dialog } from "bits-ui";
  import { betaDialog, betaHash } from "../lib/beta.svelte";
  import { betaGroupUrl, betaTestingUrl } from "../lib/config";
  import Icon from "./Icon.svelte";

  $effect(() => {
    const onHashChange = (): void => {
      if (location.hash === betaHash) {
        betaDialog.open = true;
      }
    };
    window.addEventListener("hashchange", onHashChange);
    return () => window.removeEventListener("hashchange", onHashChange);
  });

  function close(): void {
    betaDialog.open = false;
    // so the same link opens it again
    if (location.hash === betaHash) {
      history.replaceState(
        history.state,
        "",
        location.pathname + location.search,
      );
    }
  }
</script>

<Dialog.Root
  open={betaDialog.open}
  onOpenChange={(open) => {
    if (!open) {
      close();
    }
  }}
>
  <Dialog.Overlay>
    {#snippet child({ props: overlay })}
      <div {...overlay} class="backdrop fades">
        <Dialog.Content forceMount preventScroll={false}>
          {#snippet child({ props: content })}
            <div {...content} class="sheet" style:contain="none">
              <header>
                <Dialog.Title level={2}>
                  {#snippet child({ props: title })}
                    <h2 {...title}>Join the Android beta</h2>
                  {/snippet}
                </Dialog.Title>
                <Dialog.Close>
                  {#snippet child({ props: closeButton })}
                    <button
                      {...closeButton}
                      type="button"
                      class="icon-button"
                      aria-label="Close"
                      title="Close"
                    >
                      <Icon name="close" size={18} />
                    </button>
                  {/snippet}
                </Dialog.Close>
              </header>
              <div class="body">
                <p>
                  SubTube for Android is in a beta on Google Play. Anyone can
                  join, from a phone or a computer.
                </p>
                <ol>
                  <li>
                    Join the
                    <a
                      href={betaGroupUrl}
                      target="_blank"
                      rel="noopener noreferrer"
                      >hafa-beta Google Group</a
                    >
                    with the Google account you use on Google Play. The one
                    group covers every hafa app; you still choose which apps to
                    install.
                  </li>
                  <li>
                    Open
                    <a
                      href={betaTestingUrl}
                      target="_blank"
                      rel="noopener noreferrer"
                      >SubTube's testing page on Google Play</a
                    >, tap "Become a tester", then install SubTube from the
                    Google Play link on that page.
                  </li>
                </ol>
              </div>
            </div>
          {/snippet}
        </Dialog.Content>
      </div>
    {/snippet}
  </Dialog.Overlay>
</Dialog.Root>

<style>
  /* as InfoDialog's */
  .backdrop {
    position: fixed;
    inset: 0;
    z-index: 25;
    display: grid;
    place-items: center;
    padding: 16px;
    background: var(--scrim);
  }

  .sheet {
    width: 100%;
    max-width: 480px;
    max-height: calc(100vh - 32px);
    display: flex;
    flex-direction: column;
    border: 1px solid var(--border);
    border-radius: 12px;
    background: var(--page);
    box-shadow: 0 12px 32px var(--shadow);
    overflow: hidden;
  }

  header {
    display: flex;
    align-items: center;
    gap: 4px;
    padding: 16px 16px 8px 24px;
  }

  h2 {
    flex: 1;
    min-width: 0;
    margin: 0;
    font-size: 22px;
    line-height: 28px;
  }

  .body {
    padding: 0 24px 24px;
    overflow-y: auto;
    font-size: 15px;
    line-height: 1.6;
    overflow-wrap: break-word;
  }

  p {
    margin: 0 0 12px;
  }

  ol {
    margin: 0;
    padding-left: 1.25em;
  }

  li {
    margin: 6px 0;
  }
</style>
