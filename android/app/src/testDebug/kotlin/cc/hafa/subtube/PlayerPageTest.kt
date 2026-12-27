package cc.hafa.subtube

import android.os.Looper
import cc.hafa.subtube.core.FeedItem
import cc.hafa.subtube.core.Playback
import cc.hafa.subtube.core.PlaybackFeed
import cc.hafa.subtube.core.PlayerState
import cc.hafa.subtube.core.PlaylistControls
import cc.hafa.subtube.core.PlaylistPlace
import cc.hafa.subtube.core.PlaylistStart
import cc.hafa.subtube.core.ProgressUpload
import cc.hafa.subtube.ui.PlayerBridge
import cc.hafa.subtube.ui.PlayerPage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** What a played video's saves were, and nothing else of a feed; a playlist starts at its last video, 42 seconds in. */
private class Saves : PlaybackFeed {
    val uploads: MutableList<ProgressUpload> = mutableListOf()
    val places: MutableList<PlaylistPlace?> = mutableListOf()

    override fun recordProgress(id: String, position: Double, playerDuration: Double, ended: Boolean, upload: ProgressUpload, place: PlaylistPlace?) {
        uploads.add(upload)
        places.add(place)
    }

    override fun playlistStart(id: String, videos: List<String>): PlaylistStart = PlaylistStart(videos.lastIndex, 42.0)

    override fun setWatched(id: String, watched: Boolean) = Unit

    override fun findItem(id: String): FeedItem? = null
}

/** A playlist's player that only writes down where it was started or made again and how often it was sent on. */
private class Controls : PlaylistControls {
    val starts: MutableList<PlaylistStart> = mutableListOf()
    val remakes: MutableList<Int> = mutableListOf()
    var skips: Int = 0

    override fun load(start: PlaylistStart) {
        starts.add(start)
    }

    override fun playAt(index: Int) {
        starts.add(PlaylistStart(index, 0.0))
    }

    override fun playNext() {
        skips += 1
    }

    override fun remake(index: Int) {
        remakes.add(index)
    }
}

/** The player page's reports and what may play: the token, a sheet over the player, and the app off the screen. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class PlayerPageTest {
    private val saves = Saves()
    private val controls = Controls()
    private val page = PlayerPage()
    private var pauses = 0
    private var resumes = 0
    private var ended = 0

    private fun load(isPlaylist: Boolean = false): String {
        page.pause = { pauses += 1 }
        page.resume = { resumes += 1 }
        return page.load(Playback("video", isPlaylist, saves, controls) { ended += 1 })
    }

    /** Load a playlist of "a" and "b" whose player is ready and has reported the first. */
    private fun loadPlaylist(): String {
        val token = load(isPlaylist = true)
        send("""{"token":"$token","kind":"playlist","videos":["a","b"]}""")
        send("""{"token":"$token","kind":"state","code":-1,"index":0,"count":2}""")
        return token
    }

    private fun send(message: String) {
        PlayerBridge(page).postMessage(message)
        shadowOf(Looper.getMainLooper()).idle()
    }

    @Test
    fun aReportWithAnotherPagesTokenIsDropped() {
        val first = load()
        val second = load()
        assertFalse(first == second)
        send("""{"token":"$first","kind":"failed"}""")
        send("""{"token":"","kind":"failed"}""")
        assertFalse(page.failed)
        send("""{"token":"$first","kind":"state","code":0,"time":90,"duration":90}""")
        assertEquals(0, ended)
        send("""{"token":"$second","kind":"state","code":0,"time":90,"duration":90}""")
        assertEquals(1, ended)
        send("""{"token":"$second","kind":"failed"}""")
        assertTrue(page.failed)
    }

    @Test
    fun aPlaylistIsStartedWhereTheFeedSaysAndSavesItsPlayingVideo() {
        val token = load(isPlaylist = true)
        send("""{"token":"other","kind":"playlist","videos":["a","b"]}""")
        assertTrue(controls.starts.isEmpty())
        send("""{"token":"$token","kind":"playlist","videos":["a","b"]}""")
        assertEquals(listOf(PlaylistStart(1, 42.0)), controls.starts)
        send("""{"token":"$token","kind":"state","code":1,"time":42,"duration":90,"video":"b","index":1,"count":2}""")
        send("""{"token":"$token","kind":"state","code":2,"time":45,"duration":90,"video":"b","index":1,"count":2}""")
        assertEquals(listOf<PlaylistPlace?>(PlaylistPlace("b", 0.75)), saves.places)
    }

    @Test
    fun aVideoThePlayerCannotPlayEndsAndNothingIsSaved() {
        val token = load()
        send("""{"token":"other","kind":"error","code":150}""")
        assertEquals(0, ended)
        send("""{"token":"$token","kind":"error","code":150}""")
        assertEquals(1, ended)
        assertTrue(saves.uploads.isEmpty())
    }

    @Test
    fun aPlaylistGoesOnFromTheVideoAnErrorNamesAndIsOverAtTheLast() {
        val token = loadPlaylist()
        send("""{"token":"other","kind":"error","code":150,"index":0,"count":2}""")
        assertEquals(0, controls.skips)
        send("""{"token":"$token","kind":"error","code":150,"index":0,"count":2}""")
        assertEquals(1, controls.skips)
        assertEquals(0, ended)
        send("""{"token":"$token","kind":"error","code":150,"index":1,"count":2}""")
        assertEquals(1, controls.skips)
        assertEquals(1, ended)
        assertTrue(saves.uploads.isEmpty())
    }

    @Test
    fun aPlaylistThatGoesOnUnderASheetIsPausedUntilItCloses() {
        val token = loadPlaylist()
        page.cover(true)
        send("""{"token":"$token","kind":"error","code":150,"index":0,"count":2}""")
        assertEquals(1, controls.skips)
        send("""{"token":"$token","kind":"state","code":1,"time":0,"duration":90,"video":"b","index":1,"count":2}""")
        assertEquals(1, pauses)
        page.cover(false)
        assertEquals(1, resumes)
    }

    @Test
    fun aPlaylistThatGoesOnOffTheScreenIsPausedAndStaysPaused() {
        val token = loadPlaylist()
        page.stop()
        send("""{"token":"$token","kind":"error","code":150,"index":0,"count":2}""")
        assertEquals(1, controls.skips)
        send("""{"token":"$token","kind":"state","code":1,"time":0,"duration":90,"video":"b","index":1,"count":2}""")
        assertEquals(2, pauses)
        page.start()
        assertEquals(0, resumes)
    }

    @Test
    fun aPlayerMadeAgainUnderASheetOrOffTheScreenIsPausedWhenItPlays() {
        for (stopped in listOf(false, true)) {
            val token = load(isPlaylist = true)
            page.cover(!stopped)
            if (stopped) {
                page.stop()
            }
            pauses = 0
            controls.remakes.clear()
            send("""{"token":"$token","kind":"playlist","videos":[]}""")
            send("""{"token":"$token","kind":"error","code":150,"index":-1,"count":0}""")
            assertEquals(listOf(1), controls.remakes)
            send("""{"token":"$token","kind":"playlist","videos":["a","b"]}""")
            send("""{"token":"$token","kind":"state","code":1,"time":0,"duration":90,"video":"b","index":1,"count":2}""")
            assertEquals(1, pauses)
        }
        page.start()
        assertEquals(0, resumes)
    }

    @Test
    fun whatIsNotAReportIsDropped() {
        val token = load()
        send("not a report")
        send("""{"kind":"failed"}""")
        send("""{"token":"$token","kind":"something else"}""")
        assertFalse(page.failed)
    }

    @Test
    fun noReportIsTakenOnceThePageIsClosed() {
        val token = load()
        page.close()
        send("""{"token":"$token","kind":"failed"}""")
        assertFalse(page.failed)
    }

    @Test
    fun aCoveredVideoPausesAndPlaysAgainOnceClear() {
        val token = load()
        page.stateChanged(token, PlayerState.PLAYING, 10.0, 90.0)
        page.cover(true)
        assertEquals(1, pauses)
        page.stateChanged(token, PlayerState.PAUSED, 10.0, 90.0)
        page.cover(false)
        assertEquals(1, resumes)
    }

    @Test
    fun aVideoTheUserPausedStaysPausedWhenASheetCloses() {
        val token = load()
        page.stateChanged(token, PlayerState.PAUSED, 10.0, 90.0)
        page.cover(true)
        page.cover(false)
        assertEquals(0, pauses)
        assertEquals(0, resumes)
    }

    @Test
    fun aVideoThatStartsUnderASheetIsPausedUntilItCloses() {
        val token = load()
        page.cover(true)
        assertEquals(0, pauses)
        send("""{"token":"$token","kind":"state","code":1,"time":0,"duration":90}""")
        assertEquals(1, pauses)
        page.cover(false)
        assertEquals(1, resumes)
    }

    @Test
    fun leavingTheScreenSavesAtOnceAndPausesAndComingBackDoesNotPlay() {
        val token = load()
        page.stateChanged(token, PlayerState.PLAYING, 10.0, 90.0)
        page.stop()
        assertEquals(listOf(ProgressUpload.NOW), saves.uploads)
        assertEquals(1, pauses)
        page.start()
        assertEquals(0, resumes)
    }

    @Test
    fun aPageThatStartsPlayingOffTheScreenIsPaused() {
        val token = load()
        page.stop()
        assertEquals(1, pauses)
        // the page finished loading after the app left, and its player started
        send("""{"token":"$token","kind":"state","code":1,"time":0,"duration":90}""")
        assertEquals(2, pauses)
        page.start()
        assertEquals(0, resumes)
        page.stateChanged(token, PlayerState.PLAYING, 0.0, 90.0)
        assertEquals(2, pauses)
    }

    @Test
    fun aSheetClosedOffTheScreenDoesNotPlay() {
        val token = load()
        page.stateChanged(token, PlayerState.PLAYING, 10.0, 90.0)
        page.cover(true)
        page.stop()
        page.cover(false)
        assertEquals(0, resumes)
    }
}
