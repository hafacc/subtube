package cc.hafa.subtube

import android.app.Application
import android.content.Context
import cc.hafa.subtube.auth.GoogleAuth
import cc.hafa.subtube.auth.PlayAuthorization
import cc.hafa.subtube.auth.PlayServicesAuthorization
import cc.hafa.subtube.core.DriveClient
import cc.hafa.subtube.core.FETCH_CONCURRENCY
import cc.hafa.subtube.core.ShortsProbe
import cc.hafa.subtube.core.YouTubeClient
import cc.hafa.subtube.core.isChannelId
import cc.hafa.subtube.data.AccountPrefs
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import okhttp3.Dispatcher
import okhttp3.OkHttpClient

/** How many requests may run at once beside the channel fetches: Drive's, which go to the same host, and a picture or two. */
private const val REQUESTS_BESIDE_FETCHES = 4

/** Holds the app-wide clients, so every screen shares one HTTP connection pool. */
open class SubtubeApp : Application(), SingletonImageLoader.Factory {
    /**
     * The one HTTP client, and so the one connection pool. OkHttp's own limit
     * of 5 requests a host is under the [FETCH_CONCURRENCY] channels fetched
     * at once, and Drive shares their host.
     */
    val http: OkHttpClient by lazy {
        httpBuilder()
            .dispatcher(Dispatcher().apply { maxRequestsPerHost = FETCH_CONCURRENCY + REQUESTS_BESIDE_FETCHES })
            .build()
    }

    /** What [http] is built from; tests answer for Google here. */
    protected open fun httpBuilder(): OkHttpClient.Builder = OkHttpClient.Builder()

    /** Play services' part of signing in; tests put their own in its place. */
    protected open fun playAuthorization(): PlayAuthorization = PlayServicesAuthorization(this)

    /** The YouTube Data API. */
    val youtube: YouTubeClient by lazy { YouTubeClient(http) }

    /** The Drive app folder. */
    val drive: DriveClient by lazy { DriveClient(http) }

    /** Asks youtube.com whether a video is a Short, for when a channel's Shorts list can't be read. */
    val shortsProbe: ShortsProbe by lazy { ShortsProbe(http) }

    /** Google sign-in and tokens. */
    val auth: GoogleAuth by lazy { GoogleAuth(playAuthorization(), http, ::isTokenOf) }

    private suspend fun isTokenOf(token: String, accountId: String): Boolean =
        if (isChannelId(accountId)) {
            // kept by an earlier version, and not yet filed under its Google id
            youtube.fetchOwnChannelId(token) == accountId
        } else {
            val id = drive.about(token).permissionId ?: throw IOException("Drive gave no id for the account")
            id == accountId
        }

    /** What this install remembers: the account, its device id, the theme. */
    val prefs: AccountPrefs by lazy { AccountPrefs(this) }

    /** Outlives every screen, so a pending Drive upload isn't cut off when one closes. */
    val backgroundScope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun newImageLoader(context: PlatformContext): ImageLoader =
        ImageLoader.Builder(context)
            .components { add(OkHttpNetworkFetcherFactory(callFactory = { http })) }
            .build()
}

/** The [SubtubeApp] this context belongs to. */
val Context.subtube: SubtubeApp get() = applicationContext as SubtubeApp
