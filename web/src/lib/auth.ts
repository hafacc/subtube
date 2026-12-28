import {
  ExtensionMissingError,
  RenewalFailedError,
  ShownError,
  SignInRequiredError,
} from "./errors";
import { type Platform, platform, type Token } from "./platform";
import { TokenExpiredError } from "./youtube";

// Renew a little before expiry so in-flight calls never 401.
const REFRESH_MARGIN_MS = 5 * 60 * 1000;
/** How long a silent renewal may take before it counts as failed. */
const RENEWAL_TIMEOUT_MS = 20 * 1000;

/** The account a token renewed without UI must be for. */
export interface ExpectedAccount {
  /** the account's id, which tells whether another account has taken its place */
  id: string;
  /** the Google account's address, passed to Google as the hint; absent when it isn't known */
  loginHint?: string;
  /** whether a token is this account's */
  owns(token: string): Promise<boolean>;
}

/** A token and when it runs out. */
export interface MintedToken {
  /** the Google access token */
  accessToken: string;
  /** epoch milliseconds */
  expiresAt: number;
}

let accessToken: string | null = null;
let expiresAt = 0;
let renewal: Promise<string> | null = null;
let expected: ExpectedAccount | null = null;

function minted({ accessToken, expiresIn }: Token): MintedToken {
  return { accessToken, expiresAt: Date.now() + expiresIn * 1000 };
}

/** Make a token the one every request uses; it must be the account's given to {@link expectAccount}. */
export function useToken(token: MintedToken): void {
  accessToken = token.accessToken;
  expiresAt = token.expiresAt;
}

function tokenIsFresh(): boolean {
  return accessToken !== null && Date.now() < expiresAt - REFRESH_MARGIN_MS;
}

/** Whether a token with time left is at hand. */
export function hasToken(): boolean {
  return tokenIsFresh();
}

/** Forget the token without telling the extension, e.g. when another tab changed the account. */
export function forgetToken(): void {
  accessToken = null;
  expiresAt = 0;
}

/**
 * Say whose tokens silent renewals are for: one that turns out to be another
 * account's is not used. Null while nobody is signed in. A change of account
 * forgets the last one's token, and a renewal still running for it is not used.
 */
export function expectAccount(account: ExpectedAccount | null): void {
  if (account?.id !== expected?.id) {
    forgetToken();
    renewal = null;
  }
  expected = account;
}

async function required(): Promise<Platform> {
  const current = await platform();
  if (current) {
    return current;
  } else {
    throw new ExtensionMissingError();
  }
}

async function renew(
  current: Platform,
  account: ExpectedAccount | null,
  refused: boolean,
): Promise<string> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(
      () => reject(new Error("silent renewal timed out")),
      RENEWAL_TIMEOUT_MS,
    );
  });
  /** a token and whether it is the account's; null when there is none */
  const ask = async (
    fresh: boolean,
  ): Promise<{ token: MintedToken; owned: boolean } | null> => {
    const answer = await Promise.race([
      current.silentToken({
        ...(account?.loginHint ? { loginHint: account.loginHint } : {}),
        ...(fresh ? { fresh } : {}),
      }),
      timeout,
    ]);
    if (answer) {
      const token = minted(answer);
      const owned = !account || (await account.owns(token.accessToken));
      return { token, owned };
    } else {
      return null;
    }
  };
  try {
    let answer = await ask(refused);
    if (answer && !answer.owned && !refused) {
      // the extension keeps one token, which a sign-in as another account may have replaced
      answer = await ask(true);
    }
    if (answer?.owned && expected?.id === account?.id) {
      useToken(answer.token);
      return answer.token.accessToken;
    } else {
      throw new SignInRequiredError();
    }
  } catch (caught) {
    // the extension's own failures keep their message: signing in goes through it too
    if (caught instanceof ShownError) {
      throw caught;
    } else {
      throw new RenewalFailedError({ cause: caught });
    }
  } finally {
    clearTimeout(timer);
  }
}

/**
 * A new token without UI; rejects with {@link SignInRequiredError} when there
 * is none, or when Google answers for another account than the one signed in,
 * and with {@link RenewalFailedError} when the attempt itself failed.
 * `refused` says Google refused the token at hand, so the extension must not
 * hand that one back.
 */
export function silentRefresh(refused = false): Promise<string> {
  if (renewal) {
    return renewal;
  } else {
    const account = expected;
    const started = required()
      .then((current) => renew(current, account, refused))
      .finally(() => {
        if (renewal === started) {
          renewal = null;
        }
      });
    renewal = started;
    return started;
  }
}

/** A token with time left, renewed silently when needed. */
export async function getValidToken(): Promise<string> {
  if (tokenIsFresh() && accessToken) {
    return accessToken;
  } else {
    return silentRefresh();
  }
}

/**
 * Interactive sign-in through the extension. Google's account chooser may give
 * another account, so nothing uses the token until {@link useToken}.
 */
export async function signIn(): Promise<MintedToken> {
  return minted(await (await required()).signIn());
}

/** Have the extension forget the token of a sign-in that came to nothing; the one in use here stays. */
export async function discardSignIn(): Promise<void> {
  await (await required()).signOut();
}

/** Forget the token here and in the extension; Google's grant stays. */
export async function signOut(): Promise<void> {
  forgetToken();
  await (await required()).signOut();
}

/** Forget the token and withdraw the grant at Google, which signs every device out. */
export async function revokeAccess(): Promise<void> {
  const current = await required();
  forgetToken();
  await current.revoke();
}

/**
 * Run a Google request with a token; when Google refuses the token, run the
 * request once more with a newer one: the one another request has renewed
 * meanwhile, or else one renewed silently now. It is not run again once
 * another account is signed in.
 */
export async function withToken<Result>(
  request: (token: string) => Promise<Result>,
): Promise<Result> {
  const accountId = expected?.id;
  const used = await getValidToken();
  try {
    return await request(used);
  } catch (caught) {
    if (!(caught instanceof TokenExpiredError) || expected?.id !== accountId) {
      throw caught;
    } else if (accessToken !== null && accessToken !== used && tokenIsFresh()) {
      return request(accessToken);
    } else {
      forgetToken();
      return request(await silentRefresh(true));
    }
  }
}
