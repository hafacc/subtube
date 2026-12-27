package cc.hafa.subtube.core

/** When a saved position goes to Drive. */
enum class ProgressUpload {
    /** Only with the next upload, whatever starts it. */
    LATER,

    /** After the usual pause. */
    SOON,

    /** At once. */
    NOW,
}

/** The player states playback reacts to. */
enum class PlayerState { PLAYING, PAUSED, ENDED, OTHER }

/** What a playing entry reads from and saves to the feed. */
interface PlaybackFeed {
    /**
     * Save how far a video has been played: [position] of [playerDuration]
     * seconds, [ended] when the player reported the end. For a playlist,
     * [place] is where in it the player is.
     */
    fun recordProgress(id: String, position: Double, playerDuration: Double, ended: Boolean, upload: ProgressUpload, place: PlaylistPlace? = null)

    /** Mark a video or playlist watched. */
    fun setWatched(id: String, watched: Boolean)

    /** A loaded entry by id. */
    fun findItem(id: String): FeedItem?

    /** Where a playlist starts when opened, among the [videos] its player loaded. */
    fun playlistStart(id: String, videos: List<String>): PlaylistStart
}

/** What playback asks of the player of a playlist. */
interface PlaylistControls {
    /** Load the playlist and play it from [start]. */
    fun load(start: PlaylistStart)

    /** Play the loaded playlist's video at [index]. */
    fun playAt(index: Int)

    /** Play the playlist's next video. */
    fun playNext()

    /** Put a new player, made with the playlist's video at [index], in this one's place; nothing more comes from the old one. */
    fun remake(index: Int)
}

/** How many videos that can't play a playlist's start looks past before the playlist is over. */
private const val MAX_BAD_STARTS = 25

/** How many ticks a playlist's loading video may go unreported before its player is made again. */
private const val SILENT_TICKS = 2

/** How many players that come without their playlist's videos and report nothing are made again. */
private const val MAX_BLANK_STARTS = 3

/** How far the player of a playlist has come. */
private enum class PlayerStage {
    /** Not ready, or of no more use: what comes in is dropped. */
    MAKING,

    /** Ready, with nothing reported since. */
    READY,

    /** It has changed state, so its playlist is loaded. */
    REPORTED,
}

/** A video at [index] whose loading reports nothing if it can't play; [isBlank] when the player came without the playlist's videos. */
private class SilentStart(val index: Int, val isBlank: Boolean) {
    /** How many ticks have passed with nothing reported. */
    var ticks: Int = 0
}

/**
 * One entry in one player, wherever the player is drawn: saves the position
 * of a video, or of a playlist's video, as it plays and marks it watched at
 * the player's reported end.
 *
 * The player reports through [positionChanged] and [stateChanged]. Nothing is
 * saved for a live broadcast; a playlist is marked when its last video ends.
 * [onEnded] runs once the entry is over, which a video the player can't play
 * is at once; a playlist skips such a video ([failed]), through [controls].
 */
class Playback(
    private val id: String,
    private val isPlaylist: Boolean,
    private val feed: PlaybackFeed,
    private val controls: PlaylistControls,
    private val onEnded: () -> Unit,
) {
    private var position = 0.0
    private var duration = 0.0

    // the playlist's video that is playing, and its place among those the player loaded
    private var video: String? = null
    private var playlistIndex = 0
    private var playlistCount = 0
    private var playing = false

    // from the first time the video plays until it ends: while set, its position is worth saving
    private var tracking = false

    // the place in the playlist of the video that can't play, until another one is there
    private var failedIndex: Int? = null

    // a playlist's video can't play, and the player hasn't said which one
    private var failedUnplaced = false

    private var stage = PlayerStage.MAKING

    // the place in the playlist of the video the player is made with
    private var madeAt = 0
    private var badStarts = 0

    // how many videos the player loaded; null until it has said
    private var loadedCount: Int? = null

    private var silent: SilentStart? = null

    // made again for reporting nothing: a video that is only slow is then waited for
    private var patient = false
    private var blankStarts = 0

    // put away by [close]: nothing the player reports is saved any more
    private var closed = false

    // the whole second last saved, and whether an upload was asked for with it; null when nothing saved stands
    private var savedSecond: Long? = null
    private var savedUpload = ProgressUpload.LATER

    /** Whether the position is saved: not for a live broadcast. */
    private fun savesPosition(): Boolean = (feed.findItem(id) as? Video)?.liveStatus != LiveStatus.LIVE

    /** The player has cued the playlist, with the [videos] it loaded: start it where the feed says. */
    fun playlistReady(videos: List<String>) {
        if (closed) {
            return
        }
        stage = PlayerStage.READY
        val isBlank = videos.isEmpty()
        if (!isBlank) {
            loadedCount = videos.size
        }
        // a video before the one the player was made with is passed over
        val start = feed.playlistStart(id, videos).let { saved -> if (saved.index < madeAt) PlaylistStart(madeAt, 0.0) else saved }
        if (start.position > 0 || isBlank) {
            // loading reports no error when the video it starts at can't play
            val isWaitedFor = if (isBlank) blankStarts >= MAX_BLANK_STARTS else patient
            silent = if (isWaitedFor) null else SilentStart(start.index, isBlank)
            controls.load(start)
        } else {
            controls.playAt(start.index)
        }
    }

    /**
     * Have the player made again at the playlist's video at [index]. Only a
     * player's first video is sure to report that it can't play, and after
     * such a report the player takes no other video of its playlist.
     */
    private fun remake(index: Int) {
        madeAt = index
        stage = PlayerStage.MAKING
        silent = null
        controls.remake(index)
    }

    /** Start the playlist after the video its player was made with, which can't play. */
    private fun startLater() {
        // the player doesn't say how many videos there are until one can play
        val count = loadedCount ?: (feed.findItem(id) as? Playlist)?.itemCount ?: Int.MAX_VALUE
        badStarts += 1
        if (madeAt + 1 < count && badStarts < MAX_BAD_STARTS) {
            remake(madeAt + 1)
        } else {
            stage = PlayerStage.MAKING
            silent = null
            giveUp()
        }
    }

    /**
     * The player is [position] seconds into a video [duration] seconds long;
     * for a playlist, [video] is the id of its playing video, at
     * [playlistIndex] of the [playlistCount] the player loaded.
     */
    fun positionChanged(position: Double, duration: Double, video: String? = null, playlistIndex: Int = 0, playlistCount: Int = 0) {
        if (video != this.video) {
            // the same second of another video is not saved yet
            savedSecond = null
        }
        this.position = position
        this.duration = duration
        this.video = video
        this.playlistIndex = playlistIndex
        this.playlistCount = playlistCount
    }

    /** Save the position of a video that has played, unless that second is saved already. */
    fun save(upload: ProgressUpload) {
        val second = position.toLong()
        // saving the same second again would only make it newer than what another device saved since
        val alreadySaved = second == savedSecond && (upload == ProgressUpload.LATER || savedUpload != ProgressUpload.LATER)
        val playing = video.takeIf { failedIndex == null && !failedUnplaced }
        if (!closed && tracking && savesPosition() && !alreadySaved && (!isPlaylist || playing != null)) {
            if (isPlaylist) {
                // a playlist has no length, so its video's is not passed as one
                val progress = playlistProgress(playlistIndex, playlistCount, position, duration)
                feed.recordProgress(id, position, 0.0, ended = false, upload, PlaylistPlace(checkNotNull(playing), progress))
            } else {
                feed.recordProgress(id, position, duration, ended = false, upload)
            }
            savedSecond = second
            savedUpload = upload
        }
    }

    /** Save the position for Drive soon, then nothing more: what the player reports after this is dropped. */
    fun close() {
        save(ProgressUpload.SOON)
        closed = true
    }

    /** The regular save while playing, kept on this device only; call it while not playing too, for a playlist's player that reports nothing. */
    fun tick() {
        val waiting = silent
        if (playing) {
            save(ProgressUpload.LATER)
        } else if (failedUnplaced && !closed) {
            failedUnplaced = false
            giveUp()
        } else if (waiting != null && !closed) {
            waiting.ticks += 1
            if (waiting.ticks >= SILENT_TICKS) {
                if (waiting.isBlank) {
                    blankStarts += 1
                } else {
                    patient = true
                }
                remake(waiting.index)
            }
        }
    }

    private fun finish() {
        tracking = false
        savedSecond = null
        if (!isPlaylist && savesPosition()) {
            feed.recordProgress(id, position, duration, ended = true, ProgressUpload.SOON)
        } else {
            feed.setWatched(id, true)
        }
        onEnded()
    }

    /** The entry is over without having ended: unmarked, and with its saved position as it was. */
    private fun giveUp() {
        tracking = false
        onEnded()
    }

    /**
     * The player can't play the video: it is over, without being marked. A
     * playlist goes on from its video at [playlistIndex] of [playlistCount]
     * to the next, and is over in the same way when there is none. When that
     * is the video its player was made with, the player is made again at the
     * next one.
     */
    fun failed(playlistIndex: Int = 0, playlistCount: Int = 0) {
        if (closed) {
            return
        }
        if (!isPlaylist) {
            giveUp()
        } else if (stage == PlayerStage.REPORTED) {
            skip(playlistIndex, playlistCount)
        } else if (stage == PlayerStage.READY) {
            startLater()
        }
    }

    /** Go on from the playlist's video that can't play, once however often its error is reported. */
    private fun skip(index: Int, count: Int) {
        failedUnplaced = !isPlaced(index, count)
        if (!failedUnplaced && index != failedIndex) {
            failedIndex = index
            if (index >= count - 1) {
                giveUp()
            } else {
                controls.playNext()
            }
        }
    }

    /** Whether the player has said where it is among the videos it loaded. */
    private fun isPlaced(index: Int, count: Int): Boolean = count > 0 && index >= 0

    /**
     * The player changed state, [position] seconds into a video [duration]
     * seconds long; for a playlist, [video] is the id of its playing video,
     * at [playlistIndex] of the [playlistCount] the player loaded, the last
     * of which ends the playlist.
     */
    fun stateChanged(state: PlayerState, position: Double, duration: Double, video: String? = null, playlistIndex: Int = 0, playlistCount: Int = 0) {
        if (closed || (isPlaylist && stage == PlayerStage.MAKING)) {
            return
        }
        stage = PlayerStage.REPORTED
        silent = null
        positionChanged(position, duration, video, playlistIndex, playlistCount)
        val wasPlaying = playing
        playing = state == PlayerState.PLAYING
        tracking = tracking || playing
        val placed = isPlaced(playlistIndex, playlistCount)
        if (playing) {
            failedIndex = null
            failedUnplaced = false
        } else if (failedUnplaced) {
            skip(playlistIndex, playlistCount)
        } else if (placed && playlistIndex != failedIndex) {
            failedIndex = null
        }
        val endsPlaylist = placed && playlistIndex >= playlistCount - 1 && failedIndex == null
        if (state == PlayerState.ENDED && (!isPlaylist || endsPlaylist)) {
            finish()
        } else if (state == PlayerState.PAUSED && wasPlaying) {
            save(ProgressUpload.SOON)
        }
    }
}
