package cc.hafa.subtube.auth

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.ClearTokenRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import kotlinx.coroutines.tasks.await

/** What subtube reads: YouTube, and its own folder in Drive. */
private val SCOPES = listOf(
    "https://www.googleapis.com/auth/youtube.readonly",
    "https://www.googleapis.com/auth/drive.appdata",
)

/** Play services' answer to a request for access. */
sealed interface PlayAnswer {
    /** Access granted, to whichever account Play services chose. */
    data class Granted(val accessToken: String) : PlayAnswer

    /** Google needs the user (account choice or consent); launch this to ask. */
    data class NeedsConsent(val pendingIntent: PendingIntent) : PlayAnswer
}

/** The Play services calls behind [GoogleAuth]. */
interface PlayAuthorization {
    /** Ask for access without showing anything; with [chooseAccount] the user is to pick the account. */
    suspend fun authorize(chooseAccount: Boolean): PlayAnswer

    /** The token in what the consent screen handed back. */
    fun consentedToken(data: Intent?): String

    /** Have Play services forget [token]. */
    suspend fun clearToken(token: String)
}

/** [PlayAuthorization] through Play services' AuthorizationClient. */
class PlayServicesAuthorization(context: Context) : PlayAuthorization {
    private val client = Identity.getAuthorizationClient(context)
    private val request = AuthorizationRequest.builder()
        .setRequestedScopes(SCOPES.map(::Scope))
        .build()

    // signing out leaves Google's grant standing, so only asking for the chooser lets the user pick another account
    private val requestWithChooser = AuthorizationRequest.builder()
        .setRequestedScopes(SCOPES.map(::Scope))
        .setPrompt(AuthorizationRequest.Prompt.SELECT_ACCOUNT)
        .build()

    override suspend fun authorize(chooseAccount: Boolean): PlayAnswer {
        val result = client.authorize(if (chooseAccount) requestWithChooser else request).await()
        val pendingIntent = result.pendingIntent
        return if (result.hasResolution() && pendingIntent != null) {
            PlayAnswer.NeedsConsent(pendingIntent)
        } else {
            PlayAnswer.Granted(tokenOf(result))
        }
    }

    override fun consentedToken(data: Intent?): String = tokenOf(client.getAuthorizationResultFromIntent(data))

    override suspend fun clearToken(token: String) {
        client.clearToken(ClearTokenRequest.builder().setToken(token).build()).await()
    }

    private fun tokenOf(result: AuthorizationResult): String =
        result.accessToken ?: throw IllegalStateException("Google returned no access token")
}
