/** The address hash that opens the Android beta dialog, as hafa.cc links to it. */
export const betaHash = "#beta";

/** Whether the Android beta dialog is open. */
export const betaDialog: { open: boolean } = $state({
  // the built page has no address to read
  open: typeof location !== "undefined" && location.hash === betaHash,
});
