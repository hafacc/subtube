package cc.hafa.subtube

import android.app.PendingIntent
import android.content.Intent
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import cc.hafa.subtube.auth.PlayAnswer
import cc.hafa.subtube.auth.PlayAuthorization
import cc.hafa.subtube.core.Account
import cc.hafa.subtube.core.deviceFileName
import cc.hafa.subtube.core.syncKey
import cc.hafa.subtube.core.uploadedKey
import cc.hafa.subtube.data.FileSyncStorage
import cc.hafa.subtube.ui.Screen
import cc.hafa.subtube.ui.Session
import cc.hafa.subtube.ui.SetUpStep
import cc.hafa.subtube.ui.SubtubeViewModel
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

private const val WAIT_MS = 60_000L

/** Longer than a store waits after an edit before it uploads. */
private const val PAST_UPLOAD_DELAY_MS = 3_000L

/** One request made with a token. */
private data class Asked(val token: String, val method: String, val path: String)

/** Google for two accounts, "ada" and "bob": a token is the name of its account, a dash and anything. */
class FakeGoogle : Interceptor, PlayAuthorization {
    private val asked = CopyOnWriteArrayList<Asked>()

    /** Each account's app folder: file contents by name. */
    val folders: Map<String, MutableMap<String, String>> = mapOf("ada" to ConcurrentHashMap(), "bob" to ConcurrentHashMap())

    /** Tokens whose account can't be asked for. */
    val unidentifiable: MutableSet<String> = ConcurrentHashMap.newKeySet()

    /** Tokens Google refuses. */
    val refused: MutableSet<String> = ConcurrentHashMap.newKeySet()

    /** Tokens Play services was told to forget. */
    val cleared: MutableSet<String> = ConcurrentHashMap.newKeySet()

    /** Holds back the answer to whose token it is, for the tokens of [heldAccount]. */
    val identityGate = CountDownLatch(1)

    /** The account [identityGate] is for. */
    @Volatile
    var heldAccount: String? = null

    /** The tokens Play services gives without asking, the first not cleared; none means the user is needed. */
    @Volatile
    var silent: List<String> = emptyList()

    /** The token the consent screen ends with. */
    @Volatile
    var consented: String = ""

    /** How often the account chooser was asked for. */
    val choosers = AtomicInteger()

    /** Whether the grant was withdrawn. */
    @Volatile
    var revoked = false

    /** How often Drive was asked whose [token] is. */
    fun identified(token: String): Int = asked.count { request -> request.token == token && request.path.endsWith("/about") }

    /** What was asked with [account]'s tokens beyond whose they are. */
    fun usesOf(account: String): List<String> =
        asked.filter { request -> request.token.startsWith("$account-") && !request.path.endsWith("/about") }.map { request -> "${request.method} ${request.path}" }

    override suspend fun authorize(chooseAccount: Boolean): PlayAnswer {
        val token = silent.firstOrNull { candidate -> candidate !in cleared }
        return if (chooseAccount) {
            choosers.incrementAndGet()
            needsConsent()
        } else if (token == null) {
            needsConsent()
        } else {
            PlayAnswer.Granted(token)
        }
    }

    private fun needsConsent(): PlayAnswer =
        PlayAnswer.NeedsConsent(PendingIntent.getActivity(ApplicationProvider.getApplicationContext(), 0, Intent(), PendingIntent.FLAG_IMMUTABLE))

    override fun consentedToken(data: Intent?): String = consented

    override suspend fun clearToken(token: String) {
        cleared.add(token)
    }

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        val path = request.url.encodedPath
        val token = request.header("Authorization")?.removePrefix("Bearer ")
        return when {
            path == "/tokeninfo" -> answer(request, """{"expires_in":3600}""")
            path == "/revoke" -> {
                revoked = true
                answer(request, "{}")
            }
            token == null -> answer(request, "{}", code = 404)
            else -> {
                asked.add(Asked(token, request.method, path))
                if (token in refused) answer(request, "{}", code = 401) else answerAs(token, request, path)
            }
        }
    }

    private fun answerAs(token: String, request: Request, path: String): Response {
        val account = token.substringBefore('-')
        val folder = folders.getValue(account)
        val name = path.substringAfterLast('/')
        return when {
            path.endsWith("/about") -> {
                if (account == heldAccount) {
                    identityGate.await(WAIT_MS, TimeUnit.MILLISECONDS)
                }
                if (token in unidentifiable) {
                    throw IOException("no connection")
                }
                answer(request, """{"user":{"displayName":"$account","permissionId":"$account"}}""")
            }
            "/youtube/" in path -> answer(request, """{"items":[]}""")
            request.method == "POST" -> {
                val parts = bodyOf(request).lines().filter { line -> line.startsWith("{") }
                val created = Regex("\"name\":\"([^\"]+)\"").find(parts.first())!!.groupValues[1]
                folder[created] = parts.last()
                answer(request, fileJson(created))
            }
            request.method == "PATCH" -> {
                folder[name] = bodyOf(request)
                answer(request, fileJson(name))
            }
            request.method == "DELETE" -> {
                folder.remove(name)
                answer(request, "")
            }
            name == "files" -> answer(request, """{"files":[${folder.keys.joinToString(",", transform = ::fileJson)}]}""")
            name !in folder -> answer(request, "{}", code = 404)
            request.url.queryParameter("alt") == "media" -> answer(request, folder.getValue(name))
            else -> answer(request, fileJson(name))
        }
    }

    private fun fileJson(name: String): String = """{"id":"$name","name":"$name","modifiedTime":"now"}"""

    private fun bodyOf(request: Request): String = Buffer().also { buffer -> request.body!!.writeTo(buffer) }.readUtf8()

    private fun answer(request: Request, body: String, code: Int = 200): Response =
        Response.Builder()
            .request(request)
            .protocol(Protocol.HTTP_1_1)
            .code(code)
            .message("")
            .body(body.toResponseBody("application/json".toMediaType()))
            .build()
}

/** The app with [FakeGoogle] in place of Google and Play services. */
class SignInTestApp : SubtubeApp() {
    /** What answers for Google. */
    val google = FakeGoogle()

    override fun httpBuilder(): OkHttpClient.Builder = OkHttpClient.Builder().addInterceptor(google)

    override fun playAuthorization(): PlayAuthorization = google
}

/** Whose token is used for whom: signing in, switching accounts, renewing silently, signing out. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = SignInTestApp::class)
class SignInTest {
    private val app: SignInTestApp = ApplicationProvider.getApplicationContext()
    private val google = app.google
    private val storage = FileSyncStorage(app)
    private val ownFile = deviceFileName(app.prefs.deviceId)
    private val adasEntries = """{"version":1,"channels":{},"watched":{"adas-video":{"at":${System.currentTimeMillis()},"watched":true}}}"""

    @After
    fun release() {
        google.identityGate.countDown()
    }

    private fun waitUntil(what: String, condition: () -> Boolean) {
        val end = System.currentTimeMillis() + WAIT_MS
        while (!condition()) {
            assertTrue("timed out waiting: $what", System.currentTimeMillis() < end)
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    private fun letPass(millis: Long) {
        val end = System.currentTimeMillis() + millis
        waitUntil("$millis ms") { System.currentTimeMillis() >= end }
    }

    /** Ada was signed in and set up when the app was last closed, with her file in her Drive. */
    private fun keepAda() {
        app.prefs.account = Account(id = "ada", name = "ada")
        app.prefs.setSetUpDone("ada", true)
        app.prefs.setSetUpDone("bob", true)
        storage.write(syncKey("ada"), adasEntries)
        storage.write(uploadedKey("ada"), "true")
        google.folders.getValue("ada")[ownFile] = adasEntries
    }

    private fun startedAsAda(): SubtubeViewModel {
        keepAda()
        google.silent = listOf("ada-1")
        val model = SubtubeViewModel(app)
        waitUntil("the first load") { !model.loading }
        assertNull(model.error)
        return model
    }

    /** Press "Sign in" and pick the account of [token] on Google's screen. */
    private fun SubtubeViewModel.pick(token: String) {
        google.silent = emptyList()
        google.consented = token
        signIn()
        letPass(100)
        onConsentResult(approved = true, data = Intent())
    }

    private fun SubtubeViewModel.reload() {
        refresh()
        waitUntil("a load") { !loading }
    }

    private val SubtubeViewModel.accountId: String?
        get() = (session as? Session.SignedIn)?.account?.id

    private fun assertAdaKeptEverything(model: SubtubeViewModel) {
        assertEquals("ada", model.accountId)
        assertEquals(listOf<Screen>(Screen.Feed), model.backStack.toList())
        assertTrue("adas-video" in storage.read(syncKey("ada")).orEmpty())
        assertNotNull(storage.read(uploadedKey("ada")))
        assertEquals(emptyList<String>(), google.usesOf("bob"))
        assertTrue(google.folders.getValue("bob").isEmpty())
    }

    @Test
    fun aSwitchThatFailsAfterGooglesScreenLeavesTheAccountAsItWas() {
        val model = startedAsAda()
        google.unidentifiable.add("bob-1")
        model.pick("bob-1")
        waitUntil("the sign-in to fail") { !model.signingIn }
        assertEquals(R.string.cant_reach_google, model.error?.resId)

        model.setAutoplay(!model.settings.autoplay)
        model.reload()
        waitUntil("the edit's upload") { "autoplay" in google.folders.getValue("ada").getValue(ownFile) }
        assertAdaKeptEverything(model)
        assertTrue("autoplay" in storage.read(syncKey("ada")).orEmpty())
    }

    @Test
    fun aSwitchUnderWayUsesNoTokenOfTheNewAccountForTheOldOne() {
        val model = startedAsAda()
        google.heldAccount = "bob"
        model.pick("bob-1")
        waitUntil("the question whose token it is") { google.identified("bob-1") > 0 }
        model.reload()
        assertAdaKeptEverything(model)

        model.setAutoplay(!model.settings.autoplay)
        google.identityGate.countDown()
        waitUntil("the switch") { model.accountId == "bob" && !model.loading }
        letPass(PAST_UPLOAD_DELAY_MS)
        assertFalse(google.folders.getValue("bob").values.any { content -> "adas-video" in content || "autoplay" in content })
        // her edit waits here for her next sign-in
        assertTrue("autoplay" in storage.read(syncKey("ada")).orEmpty())
        assertNull(model.error)
    }

    @Test
    fun afterARestartASilentTokenOfAnotherAccountIsNotUsed() {
        keepAda()
        google.silent = listOf("bob-1")
        val model = SubtubeViewModel(app)
        waitUntil("the first load") { !model.loading }
        model.reload()
        assertEquals(R.string.sign_in_again, model.error?.resId)
        assertAdaKeptEverything(model)
        assertEquals(1, google.identified("bob-1"))
    }

    @Test
    fun aRenewalThatGivesAnotherAccountsTokenIsNotUsed() {
        val model = startedAsAda()
        google.refused.add("ada-1")
        google.silent = listOf("ada-1", "bob-1")
        model.reload()
        assertTrue(model.error?.offersSignIn == true)
        assertAdaKeptEverything(model)
    }

    @Test
    fun aTokenWhoseAccountCouldNotBeAskedIsNeitherUsedNorTakenForAnothers() {
        keepAda()
        google.silent = listOf("ada-1")
        google.unidentifiable.add("ada-1")
        val model = SubtubeViewModel(app)
        waitUntil("the first load") { !model.loading }
        assertEquals(R.string.cant_reach_google, model.error?.resId)
        assertEquals(emptyList<String>(), google.usesOf("ada"))

        google.unidentifiable.clear()
        model.reload()
        assertNull(model.error)
        assertTrue(google.usesOf("ada").isNotEmpty())
        assertAdaKeptEverything(model)
    }

    @Test
    fun aReconnectAnsweredForAnotherAccountAsksWhichAccount() {
        val model = startedAsAda()
        google.silent = listOf("bob-1")
        model.signIn()
        waitUntil("the chooser") { google.choosers.get() == 1 }
        assertAdaKeptEverything(model)

        google.consented = "ada-2"
        model.onConsentResult(approved = true, data = Intent())
        waitUntil("the sign-in") { !model.signingIn && !model.loading }
        assertNull(model.error)
        assertAdaKeptEverything(model)
    }

    @Test
    fun aTokenIsAskedAboutOnce() {
        val model = startedAsAda()
        model.reload()
        model.reload()
        assertEquals(1, google.identified("ada-1"))
    }

    @Test
    fun aStaleTokenPlayServicesKeptIsReplaced() {
        keepAda()
        google.refused.add("ada-1")
        google.silent = listOf("ada-1", "ada-2")
        val model = SubtubeViewModel(app)
        waitUntil("the first load") { !model.loading }
        assertNull(model.error)
        assertTrue("ada-1" in google.cleared)
        assertAdaKeptEverything(model)
    }

    @Test
    fun aFirstSignInGoesOnToTheChannels() {
        val model = SubtubeViewModel(app)
        model.pick("ada-1")
        waitUntil("the channel step") { model.setUpStep == SetUpStep.CHANNELS && !model.setUpLoading }
        assertEquals("ada", model.accountId)
        assertNull(model.setUpError)
        assertEquals("ada", app.prefs.account?.id)
        assertEquals(1, google.choosers.get())
    }

    @Test
    fun aReconnectDuringFirstRunThatFailsSaysSo() {
        app.prefs.account = Account(id = "ada", name = "ada")
        val model = SubtubeViewModel(app)
        waitUntil("the channel step") { !model.setUpLoading }
        assertEquals(R.string.sign_in_again, model.setUpError?.resId)
        google.unidentifiable.add("ada-1")
        model.pick("ada-1")
        waitUntil("the sign-in to fail") { !model.signingIn }
        assertEquals(R.string.cant_reach_google, model.setUpError?.resId)
    }

    @Test
    fun reconnectingAsTheSameAccountKeepsItsSession() {
        val model = startedAsAda()
        google.refused.add("ada-1")
        model.pick("ada-2")
        waitUntil("the sign-in") { !model.signingIn && !model.loading }
        assertNull(model.error)
        assertAdaKeptEverything(model)
        assertEquals(1, google.identified("ada-2"))
    }

    @Test
    fun signingOutForgetsTheTokenAndKeepsTheGrant() {
        val model = startedAsAda()
        model.signOut()
        waitUntil("the sign-out") { !model.signingOut }
        assertEquals(Session.SignedOut, model.session)
        assertTrue("ada-1" in google.cleared)
        assertFalse(google.revoked)
        assertNull(app.prefs.account)
    }

    @Test
    fun deletingTheProfileEmptiesTheFolderAndWithdrawsTheGrant() {
        val model = startedAsAda()
        model.deleteProfile()
        waitUntil("the delete") { !model.deletingProfile }
        assertNull(model.deleteError)
        assertEquals(Session.SignedOut, model.session)
        assertTrue(google.folders.getValue("ada").isEmpty())
        assertTrue(google.revoked)
        assertTrue("ada-1" in google.cleared)
    }

    @Test
    fun anEarlierVersionsAccountIsNotFiledUnderAnotherGoogleAccount() {
        val channelId = "UC" + "a".repeat(22)
        app.getSharedPreferences("subtube", android.content.Context.MODE_PRIVATE).edit().putString("account.id", channelId).commit()
        app.prefs.setSetUpDone(channelId, true)
        storage.write(syncKey(channelId), adasEntries)
        google.silent = listOf("bob-1")
        val model = SubtubeViewModel(app)
        waitUntil("the first load") { !model.loading }
        assertEquals(channelId, model.accountId)
        assertNotNull(storage.read(syncKey(channelId)))
        assertNull(storage.read(syncKey("bob")))
        assertTrue(google.folders.getValue("bob").isEmpty())
        assertEquals(R.string.sign_in_again, model.error?.resId)
    }
}
