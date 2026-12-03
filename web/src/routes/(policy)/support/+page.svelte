<script lang="ts">
  import PageHead from "../../../components/PageHead.svelte";
  import PageText from "../../../components/PageText.svelte";
  import { INFO_PAGES, updatedLabel } from "../../../lib/pages";

  const page = INFO_PAGES.support;
</script>

<PageHead path="support" title={page.title} description={page.description} />

<h1>{page.title}</h1>
<p class="updated">{updatedLabel(page.updated)}</p>
<PageText {page} />
