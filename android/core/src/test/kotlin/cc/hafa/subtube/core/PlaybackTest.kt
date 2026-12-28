package cc.hafa.subtube.core

import kotlin.test.Test
import kotlin.test.assertEquals

/** A feed that writes down what a [Playback] saves. */
private class RecordingFeed(private val item: FeedItem?, private val start: PlaylistStart = PlaylistStart(0, 0.0)) : PlaybackFeed {
    val saved = ArrayList<String>()

    override fun recordProgress(id: String, position: Double, playerDuration: Double, ended: Boolean, upload: ProgressUpload, place: PlaylistPlace?) {
        val inVideo = if (place == null) "" else " in ${place.video} ${place.progress}"
        saved.add("$id ${position.toInt()}/${playerDuration.toInt()} ${if (ended) "ended " else ""}${upload.name.lowercase()}$inVideo")
    }

    override fun setWatched(id: String, watched: Boolean) {
        saved.add("$id watched=$watched")
    }

    override fun findItem(id: String): FeedItem? = item

    override fun playlistStart(id: String, videos: List<String>): PlaylistStart = start
}

/** A playlist's player that writes down what a [Playback] asks of it. */
private class RecordingControls : PlaylistControls {
    val asked = ArrayList<String>()

    override fun load(start: PlaylistStart) {
        asked.add("load ${start.index} at ${start.position.toInt()}")
    }

    override fun playAt(index: Int) {
        asked.add("play $index")
    }

    override fun playNext() {
        asked.add("next")
    }

    override fun remake(index: Int) {
        asked.add("remake $index")
    }
}

class PlaybackTest {
    private var ended = 0
    private val controls = RecordingControls()

    private fun of(feed: RecordingFeed, isPlaylist: Boolean = false): Playback =
        Playback(if (isPlaylist) "PL1" else "v1", isPlaylist, feed, controls) { ended += 1 }

    /** A playlist whose player is ready with [videos], and was told where to start. */
    private fun ready(feed: RecordingFeed, videos: List<String>): Playback {
        val playback = of(feed, isPlaylist = true)
        playback.playlistReady(videos)
        controls.asked.clear()
        return playback
    }

    /** The playlist's player is at the video at [index] of [videos], which hasn't started. */
    private fun Playback.reaches(index: Int, videos: List<String>) {
        stateChanged(PlayerState.OTHER, 0.0, 0.0, videos.getOrNull(index), index, videos.size)
    }

    @Test
    fun savesNothingBeforeItHasPlayed() {
        val feed = RecordingFeed(video())
        val playback = of(feed)
        playback.tick()
        playback.save(ProgressUpload.SOON)
        playback.stateChanged(PlayerState.PAUSED, 0.0, 600.0)
        assertEquals(emptyList(), feed.saved)
    }

    @Test
    fun savesOnThisDeviceWhilePlayingAndUploadsOnPauseAndOnLeaving() {
        val feed = RecordingFeed(video())
        val playback = of(feed)
        playback.stateChanged(PlayerState.PLAYING, 0.0, 600.0)
        playback.positionChanged(5.0, 600.0)
        playback.tick()
        playback.stateChanged(PlayerState.PAUSED, 7.5, 600.0)
        playback.tick()
        playback.stateChanged(PlayerState.PLAYING, 7.5, 600.0)
        playback.positionChanged(9.0, 600.0)
        playback.save(ProgressUpload.NOW)
        assertEquals(listOf("v1 5/600 later", "v1 7/600 soon", "v1 9/600 now"), feed.saved)
    }

    @Test
    fun aPausedVideoIsNotSavedAgainOnLeaving() {
        val feed = RecordingFeed(video())
        val playback = of(feed)
        playback.stateChanged(PlayerState.PLAYING, 0.0, 600.0)
        playback.stateChanged(PlayerState.PAUSED, 7.5, 600.0)
        playback.save(ProgressUpload.NOW)
        playback.save(ProgressUpload.SOON)
        assertEquals(listOf("v1 7/600 soon"), feed.saved)
    }

    @Test
    fun aSecondSavedOnThisDeviceOnlyIsSavedAgainForAnUpload() {
        val feed = RecordingFeed(video())
        val playback = of(feed)
        playback.stateChanged(PlayerState.PLAYING, 0.0, 600.0)
        playback.positionChanged(5.0, 600.0)
        playback.tick()
        playback.tick()
        playback.save(ProgressUpload.NOW)
        playback.save(ProgressUpload.NOW)
        assertEquals(listOf("v1 5/600 later", "v1 5/600 now"), feed.saved)
    }

    @Test
    fun theEndMarksItRunsOnEndedAndStopsLaterSaves() {
        val feed = RecordingFeed(video())
        val playback = of(feed)
        playback.stateChanged(PlayerState.PLAYING, 590.0, 600.0)
        playback.stateChanged(PlayerState.ENDED, 600.0, 600.0)
        playback.save(ProgressUpload.SOON)
        assertEquals(listOf("v1 600/600 ended soon"), feed.saved)
        assertEquals(1, ended)
    }

    @Test
    fun closingSavesOnceAndDropsLaterReports() {
        val feed = RecordingFeed(video())
        val playback = of(feed)
        playback.stateChanged(PlayerState.PLAYING, 0.0, 600.0)
        playback.positionChanged(42.0, 600.0)
        playback.close()
        playback.positionChanged(43.0, 600.0)
        playback.tick()
        playback.save(ProgressUpload.SOON)
        playback.stateChanged(PlayerState.ENDED, 600.0, 600.0)
        assertEquals(listOf("v1 42/600 soon"), feed.saved)
        assertEquals(0, ended)
    }

    @Test
    fun playingAgainAfterTheEndSavesAgain() {
        val feed = RecordingFeed(video())
        val playback = of(feed)
        playback.stateChanged(PlayerState.PLAYING, 590.0, 600.0)
        playback.stateChanged(PlayerState.ENDED, 600.0, 600.0)
        playback.stateChanged(PlayerState.PLAYING, 30.0, 600.0)
        playback.save(ProgressUpload.SOON)
        assertEquals("v1 30/600 soon", feed.saved.last())
    }

    @Test
    fun aVideoThePlayerCannotPlayIsOverWithoutBeingMarked() {
        val feed = RecordingFeed(video())
        val playback = of(feed)
        playback.failed()
        playback.save(ProgressUpload.SOON)
        assertEquals(emptyList(), feed.saved)
        assertEquals(1, ended)
    }

    @Test
    fun aPlaylistGoesOnToItsNextVideoOnceHoweverOftenTheErrorIsReported() {
        val feed = RecordingFeed(playlist())
        val videos = listOf("a", "b", "c")
        val playback = ready(feed, videos)
        playback.reaches(1, videos)
        playback.failed(1, 3)
        playback.failed(1, 3)
        playback.reaches(1, videos)
        playback.failed(1, 3)
        playback.tick()
        assertEquals(listOf("next"), controls.asked)
        assertEquals(emptyList(), feed.saved)
        assertEquals(0, ended)
    }

    @Test
    fun aPlaylistGoesPastSeveralInARowAndIsOverUnmarkedAtTheLast() {
        val feed = RecordingFeed(playlist())
        val videos = listOf("a", "b", "c")
        val playback = ready(feed, videos)
        for (index in videos.indices) {
            playback.reaches(index, videos)
            playback.failed(index, 3)
        }
        playback.failed(2, 3)
        playback.stateChanged(PlayerState.ENDED, 0.0, 0.0, "c", 2, 3)
        playback.save(ProgressUpload.SOON)
        assertEquals(listOf("next", "next"), controls.asked)
        assertEquals(emptyList(), feed.saved)
        assertEquals(1, ended)
    }

    @Test
    fun aPlaylistGoesOnAgainFromAVideoTheUserWentBackTo() {
        val videos = listOf("a", "b", "c")
        val playback = ready(RecordingFeed(playlist()), videos)
        playback.reaches(1, videos)
        playback.failed(1, 3)
        playback.stateChanged(PlayerState.PLAYING, 0.0, 100.0, "a", 0, 3)
        playback.reaches(1, videos)
        playback.failed(1, 3)
        assertEquals(listOf("next", "next"), controls.asked)
    }

    @Test
    fun aPlaylistGoesOnOnceItsPlayerSaysWhereItIs() {
        val videos = listOf("a", "b")
        val playback = ready(RecordingFeed(playlist()), emptyList())
        playback.reaches(-1, emptyList())
        playback.failed(-1, 0)
        assertEquals(emptyList(), controls.asked)
        playback.reaches(0, videos)
        playback.reaches(0, videos)
        playback.tick()
        assertEquals(listOf("next"), controls.asked)
        assertEquals(0, ended)
    }

    @Test
    fun aPlaylistWhosePlayerNeverSaysWhereItIsIsOverAtTheNextTick() {
        val feed = RecordingFeed(playlist())
        val playback = ready(feed, emptyList())
        playback.reaches(-1, emptyList())
        playback.failed(-1, 2)
        assertEquals(0, ended)
        playback.tick()
        playback.tick()
        assertEquals(1, ended)
        assertEquals(emptyList(), controls.asked)
        assertEquals(emptyList(), feed.saved)
    }

    @Test
    fun aPlaylistKeepsThePlaceItHadBeforeTheSkippedVideo() {
        val feed = RecordingFeed(playlist())
        val videos = listOf("a", "b", "c", "d")
        val playback = ready(feed, videos)
        playback.stateChanged(PlayerState.PLAYING, 0.0, 100.0, "a", 0, 4)
        playback.reaches(1, videos)
        playback.failed(1, 4)
        playback.save(ProgressUpload.NOW)
        assertEquals(emptyList(), feed.saved)
        playback.stateChanged(PlayerState.PLAYING, 0.0, 100.0, "c", 2, 4)
        playback.positionChanged(50.0, 100.0, "c", 2, 4)
        playback.save(ProgressUpload.NOW)
        assertEquals(listOf("PL1 50/0 now in c 0.625"), feed.saved)
    }

    @Test
    fun aPlaylistSavesNoPlaceWhileItsPlayerHasNotSaidWhichVideoFailed() {
        val feed = RecordingFeed(playlist())
        val playback = ready(feed, listOf("a", "b"))
        playback.stateChanged(PlayerState.PLAYING, 0.0, 100.0, "a", 0, 2)
        playback.failed(-1, 0)
        playback.save(ProgressUpload.NOW)
        assertEquals(emptyList(), feed.saved)
    }

    @Test
    fun nothingHappensOnAnErrorAfterClosing() {
        val video = of(RecordingFeed(video()))
        video.close()
        video.failed()
        val unplaced = ready(RecordingFeed(playlist()), listOf("a", "b"))
        unplaced.reaches(-1, emptyList())
        unplaced.failed(-1, 0)
        unplaced.close()
        unplaced.tick()
        unplaced.failed(0, 2)
        val silent = ready(RecordingFeed(playlist(), PlaylistStart(1, 42.0)), listOf("a", "b"))
        silent.close()
        silent.tick()
        silent.tick()
        silent.failed(-1, 0)
        silent.playlistReady(listOf("a", "b"))
        assertEquals(emptyList(), controls.asked)
        assertEquals(0, ended)
    }

    /** A playlist whose player reported an error for the first video, before any state. */
    private fun badFirst(feed: RecordingFeed): Playback {
        val playback = ready(feed, emptyList())
        playback.failed(-1, 0)
        return playback
    }

    @Test
    fun aPlaylistWhoseFirstVideosCannotPlayIsMadeAgainAtEachNextOne() {
        val playback = badFirst(RecordingFeed(null))
        playback.failed(-1, 0)
        playback.playlistReady(emptyList())
        playback.failed(-1, 0)
        assertEquals(listOf("remake 1", "load 1 at 0", "remake 2"), controls.asked)
        controls.asked.clear()
        playback.playlistReady(listOf("a", "b", "c", "d"))
        assertEquals(listOf("play 2"), controls.asked)
        assertEquals(0, ended)
    }

    @Test
    fun aPlaylistWhoseFirstVideoCannotPlayStartsWhereItWasLeft() {
        for ((position, asked) in listOf(0.0 to "play 2", 40.0 to "load 2 at 40")) {
            val playback = badFirst(RecordingFeed(null, PlaylistStart(2, position)))
            controls.asked.clear()
            playback.playlistReady(listOf("a", "b", "c"))
            assertEquals(listOf(asked), controls.asked)
        }
    }

    @Test
    fun aPlaylistNoneOfWhoseVideosCanPlayIsOverUnmarked() {
        val feed = RecordingFeed(playlist().copy(itemCount = 2))
        val playback = badFirst(feed)
        playback.playlistReady(emptyList())
        repeat(2) { playback.failed(-1, 0) }
        repeat(3) { playback.tick() }
        assertEquals(listOf("remake 1", "load 1 at 0"), controls.asked)
        assertEquals(1, ended)
        assertEquals(emptyList(), feed.saved)
    }

    @Test
    fun aPlaylistOfUnknownLengthIsOverAfter25VideosThatCannotPlay() {
        val playback = badFirst(RecordingFeed(null))
        repeat(24) {
            playback.playlistReady(emptyList())
            playback.failed(-1, 0)
        }
        assertEquals(24, controls.asked.count { asked -> asked.startsWith("remake") })
        assertEquals(1, ended)
    }

    @Test
    fun aVideoLeftPartwayThatReportsNothingGetsANewPlayerAndIsSkippedOnlyForAnError() {
        val playback = of(RecordingFeed(playlist(), PlaylistStart(1, 40.0)), isPlaylist = true)
        val videos = listOf("a", "b", "c")
        playback.playlistReady(videos)
        playback.tick()
        assertEquals(listOf("load 1 at 40"), controls.asked)
        playback.tick()
        assertEquals(listOf("load 1 at 40", "remake 1"), controls.asked)
        playback.tick()
        playback.playlistReady(videos)
        repeat(5) { playback.tick() }
        assertEquals(listOf("load 1 at 40", "remake 1", "load 1 at 40"), controls.asked)
        playback.failed(-1, 0)
        playback.playlistReady(videos)
        assertEquals(listOf("remake 2", "play 2"), controls.asked.drop(3))
    }

    @Test
    fun aPlayerWithoutThePlaylistsVideosThatReportsNothingIsMadeAgainThreeTimes() {
        val playback = of(RecordingFeed(playlist()), isPlaylist = true)
        repeat(5) {
            playback.playlistReady(emptyList())
            repeat(2) { playback.tick() }
        }
        assertEquals(3, controls.asked.count { asked -> asked == "remake 0" })
        assertEquals(0, ended)
    }

    @Test
    fun aVideoLeftPartwayThatReportsAnythingKeepsItsPlayer() {
        val playback = of(RecordingFeed(playlist(), PlaylistStart(1, 40.0)), isPlaylist = true)
        playback.playlistReady(listOf("a", "b"))
        playback.tick()
        playback.reaches(1, listOf("a", "b"))
        repeat(2) { playback.tick() }
        assertEquals(listOf("load 1 at 40"), controls.asked)
    }

    @Test
    fun whatComesInBeforeANewPlayerIsReadyIsDropped() {
        val feed = RecordingFeed(playlist())
        val playback = badFirst(feed)
        playback.stateChanged(PlayerState.PLAYING, 10.0, 100.0, "a", 0, 1)
        playback.tick()
        playback.stateChanged(PlayerState.ENDED, 100.0, 100.0, "a", 0, 1)
        playback.failed(0, 1)
        assertEquals(listOf("remake 1"), controls.asked)
        assertEquals(emptyList(), feed.saved)
        assertEquals(0, ended)
    }

    @Test
    fun aLiveBroadcastSavesNoPositionAndIsMarkedAtItsEnd() {
        val feed = RecordingFeed(video(liveStatus = LiveStatus.LIVE))
        val playback = of(feed)
        playback.stateChanged(PlayerState.PLAYING, 10.0, 0.0)
        playback.tick()
        playback.stateChanged(PlayerState.PAUSED, 20.0, 0.0)
        playback.stateChanged(PlayerState.ENDED, 30.0, 0.0)
        assertEquals(listOf("v1 watched=true"), feed.saved)
    }

    @Test
    fun aPlaylistIsMarkedOnlyWhenItsLastVideoEnds() {
        val feed = RecordingFeed(playlist())
        val playback = ready(feed, listOf("a", "b"))
        playback.stateChanged(PlayerState.PLAYING, 0.0, 100.0, "a", 0, 2)
        playback.stateChanged(PlayerState.ENDED, 100.0, 100.0, "a", 0, 2)
        assertEquals(emptyList(), feed.saved)
        assertEquals(0, ended)
        playback.stateChanged(PlayerState.ENDED, 100.0, 100.0, "b", 1, 2)
        assertEquals(listOf("PL1 watched=true"), feed.saved)
        assertEquals(1, ended)
    }

    @Test
    fun aPlaylistSavesItsPlayingVideoHowFarIntoItAndThroughTheListWithNoLength() {
        val feed = RecordingFeed(playlist())
        val playback = ready(feed, listOf("a", "b"))
        playback.stateChanged(PlayerState.PLAYING, 0.0, 100.0, "a", 0, 2)
        playback.positionChanged(25.0, 100.0, "a", 0, 2)
        playback.tick()
        playback.positionChanged(25.0, 100.0, "b", 1, 2)
        playback.tick()
        playback.stateChanged(PlayerState.PAUSED, 50.5, 100.0, "b", 1, 2)
        assertEquals(listOf("PL1 25/0 later in a 0.125", "PL1 25/0 later in b 0.625", "PL1 50/0 soon in b 0.7525"), feed.saved)
    }

    @Test
    fun aPlaylistWhoseVideoIsNotKnownSavesNothing() {
        val feed = RecordingFeed(playlist())
        val playback = ready(feed, listOf("a", "b"))
        playback.stateChanged(PlayerState.PLAYING, 0.0, 100.0)
        playback.positionChanged(5.0, 100.0)
        playback.tick()
        assertEquals(emptyList(), feed.saved)
    }

    @Test
    fun aPlaylistStartsPartwayIntoTheVideoItsFeedSays() {
        of(RecordingFeed(playlist(), PlaylistStart(1, 42.0)), isPlaylist = true).playlistReady(listOf("a", "b"))
        assertEquals(listOf("load 1 at 42"), controls.asked)
    }

    @Test
    fun aPlaylistStartingAtAVideosStartPlaysItInAWayThatReportsAnError() {
        of(RecordingFeed(playlist(), PlaylistStart(1, 0.0)), isPlaylist = true).playlistReady(listOf("a", "b"))
        assertEquals(listOf("play 1"), controls.asked)
    }

    @Test
    fun aPlaylistWhosePlayerHasNoListYetIsLoaded() {
        of(RecordingFeed(playlist()), isPlaylist = true).playlistReady(emptyList())
        assertEquals(listOf("load 0 at 0"), controls.asked)
    }
}
