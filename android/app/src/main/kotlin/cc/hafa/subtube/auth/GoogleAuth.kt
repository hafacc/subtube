package cc.hafa.subtube.auth

import android.app.PendingIntent
import android.content.Intent
import cc.hafa.subtube.core.TokenExpiredException
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.FormBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.coroutines.executeAsync

/** A cached token is handed out only while it has at least this long left. */
private const val TOKEN_MIN_REMAINING_MS = 5 * 60 * 1000L

/** How long to trust a token whose lifetime tokeninfo couldn't report. */
private const val UNKNOWN_LIFETIME_MS = 10 * 60 * 1000L

private const val TOKENINFO_URL = "https://oauth2.googleapis.com/tokeninfo"
private const val REVOKE_URL = "https://oauth2.googleapis.com/revoke"

@Serializable
private data class TokenInfo(@SerialName("expires_in") val expiresIn: Long? = null)

/** A token whose account hasn't been settled yet; [GoogleAuth.use] shares it once it has. */
class MintedToken internal constructor(
    /** The access token. */
    val accessToken: String,
    internal val expiresAt: Long,
)

/** The outcome of asking for access without showing anything. */
sealed interface AuthorizeOutcome {
    /** Access granted; here is the token. */
    data class Granted(val token: MintedToken) : AuthorizeOutcome

    /** Google needs the user (account choice or consent); launch this to ask. */
    data class NeedsConsent(val pendingIntent: PendingIntent) : AuthorizeOutcome
}

/**
 * Google access through Play services' AuthorizationClient. The Android OAuth
 * client is matched by package name and signing certificate, so there is no
 * client id here and no refresh token to keep: Play services re-issues access
 * tokens silently. It doesn't say when one expires, and may hand back one it
 * cached, so the lifetime is read from tokeninfo. Nor does it say whose token
 * it gives, which can be another account's than the one signed in: a token from
 * a sign-in is shared only by [use], and one minted silently only once
 * [isOwnedBy] has said it is the account's. Signing out only forgets the
 * token on this device ([signOut]); Google's grant stands until [revoke],
 * which deleting the profile calls.
 */
class GoogleAuth(
    private val play: PlayAuthorization,
    private val http: OkHttpClient,
    /** Asks Google whether a token is an account's, by the account's id; throws when it can't be told. */
    private val isOwnedBy: suspend (token: String, accountId: String) -> Boolean,
) {
    private val json = Json { ignoreUnknownKeys = true }

    // one silent mint at a time, so callers together share its token and its check
    private val minting = Mutex()
    private val lock = Any()

    // guarded by lock: the account signed in, its token, and the last token asked about with whether it was the account's
    private var expectedId: String? = null
    private var cached: MintedToken? = null
    private var checked: Pair<String, Boolean>? = null

    /** Say whose tokens are shared from now on, null for nobody's; another account's token is dropped. */
    fun expect(accountId: String?) {
        synchronized(lock) {
            if (accountId != expectedId) {
                expectedId = accountId
                cached = null
                checked = null
            }
        }
    }

    /** Share [token], which Google has said is the account's, and expect that account from now on. */
    fun use(token: MintedToken, accountId: String) {
        synchronized(lock) {
            expect(accountId)
            cached = token
            checked = token.accessToken to true
        }
    }

    /**
     * Ask for access for a sign-in; never shows UI itself. With [chooseAccount]
     * Google is asked to let the user pick the account, as a sign-in from
     * signed out does. The token is not shared until [use].
     */
    suspend fun authorize(chooseAccount: Boolean): AuthorizeOutcome =
        when (val answer = play.authorize(chooseAccount)) {
            is PlayAnswer.NeedsConsent -> AuthorizeOutcome.NeedsConsent(answer.pendingIntent)
            is PlayAnswer.Granted -> AuthorizeOutcome.Granted(withLifetime(answer.accessToken))
        }

    /** Finish the consent flow [AuthorizeOutcome.NeedsConsent] started; the token is not shared until [use]. */
    suspend fun completeConsent(data: Intent?): MintedToken = withLifetime(play.consentedToken(data))

    private suspend fun withLifetime(token: String): MintedToken = MintedToken(token, System.currentTimeMillis() + lifetimeMs(token))

    private suspend fun lifetimeMs(token: String): Long = try {
        // in the body, not the address: a token must not end up wherever addresses are logged
        val ask = Request.Builder().url(TOKENINFO_URL).post(FormBody.Builder().add("access_token", token).build()).build()
        val body = http.newCall(ask).executeAsync().use { response ->
            if (response.isSuccessful) withContext(Dispatchers.IO) { response.body.string() } else null
        }
        body?.let { json.decodeFromString<TokenInfo>(it).expiresIn }?.times(1000) ?: UNKNOWN_LIFETIME_MS
    } catch (caught: CancellationException) {
        throw caught
    } catch (_: Exception) {
        UNKNOWN_LIFETIME_MS
    }

    /**
     * A token of the account's with time left, minted silently when needed;
     * null when only the user can grant one: signed out of Google, consent
     * withdrawn, Google answering for another account, or the account no longer
     * the one signed in. Throws when whose token it is couldn't be asked.
     */
    suspend fun silentToken(accountId: String): String? =
        freshToken(accountId) ?: minting.withLock {
            // the caller waited for may have minted one
            freshToken(accountId) ?: run {
                val (current, stale) = synchronized(lock) { (expectedId == accountId) to cached }
                if (current) {
                    // Play services would hand the same nearly-expired token back
                    stale?.let { token -> clear(token.accessToken) }
                    mint(accountId)
                } else {
                    null
                }
            }
        }

    private fun freshToken(accountId: String): String? = synchronized(lock) {
        cached?.takeIf { token -> expectedId == accountId && token.expiresAt - System.currentTimeMillis() > TOKEN_MIN_REMAINING_MS }?.accessToken
    }

    // call with minting held
    private suspend fun mint(accountId: String): String? = try {
        mintOnce(accountId)
    } catch (_: TokenExpiredException) {
        // Play services had kept a token Google no longer takes; it is cleared by now
        mintOnce(accountId)
    }

    private suspend fun mintOnce(accountId: String): String? =
        when (val answer = play.authorize(chooseAccount = false)) {
            is PlayAnswer.NeedsConsent -> null
            is PlayAnswer.Granted -> if (belongsTo(answer.accessToken, accountId)) {
                val token = withLifetime(answer.accessToken)
                synchronized(lock) {
                    if (expectedId == accountId) {
                        cached = token
                    }
                }
                token.accessToken
            } else {
                null
            }
        }

    /** Whether [token] is the account's, asked once per token: Play services hands the same one back until it expires. */
    private suspend fun belongsTo(token: String, accountId: String): Boolean {
        val known = synchronized(lock) { checked?.takeIf { (asked, _) -> expectedId == accountId && asked == token }?.second }
        return known ?: try {
            isOwnedBy(token, accountId).also { owned ->
                synchronized(lock) {
                    if (expectedId == accountId) {
                        checked = token to owned
                    }
                }
            }
        } catch (caught: TokenExpiredException) {
            clear(token)
            throw caught
        }
    }

    /** Drop a token Google rejected and mint another silently, as [silentToken] does. */
    suspend fun replaceRejected(rejected: String, accountId: String): String? {
        clear(rejected)
        return silentToken(accountId)
    }

    private suspend fun forget(token: String) {
        synchronized(lock) {
            if (cached?.accessToken == token) {
                cached = null
            }
        }
        play.clearToken(token)
    }

    private suspend fun clear(token: String) {
        try {
            forget(token)
        } catch (caught: CancellationException) {
            throw caught
        } catch (_: Exception) {
            // Play services keeps it until it expires; the copy here is already gone
        }
    }

    /**
     * Forget the token on this device. Google's grant stands, so other
     * devices stay signed in and the next sign-in here asks for no consent.
     * A failure to clear it in Play services is thrown.
     */
    suspend fun signOut() {
        synchronized(lock) { cached }?.accessToken?.let { token -> forget(token) }
    }

    /** Withdraw Google's grant and forget the token, so the next sign-in asks for consent again; an unreachable Google leaves the grant standing. */
    suspend fun revoke() {
        val (accountId, shared) = synchronized(lock) { expectedId to cached?.accessToken }
        val token = shared ?: try {
            accountId?.let { id -> silentToken(id) }
        } catch (caught: CancellationException) {
            throw caught
        } catch (_: Exception) {
            null
        }
        if (token != null) {
            try {
                val revoke = Request.Builder().url(REVOKE_URL).post(FormBody.Builder().add("token", token).build()).build()
                http.newCall(revoke).executeAsync().close()
            } catch (_: IOException) {
                // an unrevoked token still expires within the hour
            }
            clear(token)
        }
    }
}
