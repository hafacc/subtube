/// What the player plays.
public enum PlayerContent: Sendable, Hashable {
  /// One video, its position saved as it plays.
  case video(String)
  /// A real YouTube playlist, its video and position saved as it plays, and
  /// marked as a whole once its last video ends.
  case playlist(String)
}

/// The IFrame API's `PlayerState` values playback reacts to.
public enum YouTubePlayerState {
  /// The video, or a playlist's current video, is over.
  public static let ended = 0
  /// It is playing.
  public static let playing = 1
  /// It is paused.
  public static let paused = 2
}

/// When a saved position goes to Drive.
public enum ProgressUpload: Sendable, Equatable {
  /// Only with the next upload; it is kept on the device.
  case later
  /// After the usual pause.
  case soon
  /// At once.
  case now
}

/// What the app does for a playing item.
public enum PlaybackAction: Sendable, Equatable {
  /// Save how far the video has been played, and whether its player reported
  /// the end. For a playlist, `place` is where in it the player is and
  /// `duration` 0, as a playlist has no length.
  case saveProgress(
    position: Double, duration: Double, ended: Bool, upload: ProgressUpload,
    place: PlaylistPlace? = nil)
  /// Mark the item watched without a position.
  case markWatched
  /// Play the loaded playlist's video at `index`, from its start.
  case play(index: Int)
  /// Load the playlist and play its video at `index`, `position` seconds in.
  case load(index: Int, position: Double)
  /// Go on to the playlist's next video.
  case nextVideo
  /// Remove the player and make another, with the playlist's video at `index`.
  case remake(index: Int)
  /// The item is over.
  case ended
}

/// One item in one YouTube player: saves the position of a video, or of a
/// playlist's video, as it plays and marks it watched at the player's
/// reported end (shared/fixtures/watch-progress.json).
///
/// Nothing is saved for a live broadcast; a playlist is marked when its last
/// video ends, and goes on past a video that can't play
/// (``failed(clock:playlistIndex:playlistLength:)``). The position is saved
/// on the device every ``Playback/saveEvery`` seconds while playing, and for
/// Drive on pause and on ``save(upload:)``, which the app calls when the
/// player closes or the app leaves the foreground. See also
/// ``resumePosition(_:durationSeconds:)`` for where a video starts and
/// ``playlistStart(_:videos:)`` for a playlist.
public struct Playback: Sendable {
  /// How often the playing position is saved on this device, in seconds.
  public static let saveEvery = 5.0
  /// How long a playlist whose video can't play waits for its player to say
  /// which video that is, in seconds.
  public static let placeWait = 5.0
  /// How long a playlist's loading video may go unreported before its player
  /// is made again, in seconds.
  public static let silentWait = 10.0
  /// How many players that come without their playlist's videos and report
  /// nothing are made again.
  public static let maxBlankStarts = 3
  /// How many videos that can't play a playlist's start looks past before the
  /// playlist is over.
  public static let maxBadStarts = 25

  /// What is playing.
  public let content: PlayerContent
  /// Whether the position is saved: not for a live broadcast.
  public let savesPosition: Bool
  private var playing = false
  // from the first time the video plays until it ends: while set, its position is worth saving
  private var tracking = false
  private var position = 0.0
  private var duration = 0.0
  // the playlist's video that is playing, and its place among those the player loaded
  private var video: String?
  private var playlistIndex: Int?
  private var playlistLength: Int?
  private var lastRegularSave: Double?
  // the place in the playlist of the video that can't play, until another one is there
  private var failedIndex: Int?
  // when a playlist's video couldn't play, while the player hasn't said which one
  private var unplacedSince: Double?

  private enum PlayerStage {
    /// Being made again: what still comes in is the old player's.
    case making
    case made
    /// It has changed state, so its playlist is loaded.
    case reported
  }

  private var stage = PlayerStage.made
  // the place in the playlist of the video the player is made with
  private var madeAt = 0
  private var badStarts = 0
  private var count: Int?
  // a video whose loading reports nothing if it can't play, and since when, until something is reported
  private var silent: (index: Int, isBlank: Bool, since: Double)?
  // made again for reporting nothing: a video that is only slow is then waited for
  private var isPatient = false
  private var blankStarts = 0

  /// Playback of `content`; `isLive` for a broadcast that is live now,
  /// `itemCount` for how many videos a playlist is known to have.
  public init(content: PlayerContent, isLive: Bool = false, itemCount: Int? = nil) {
    self.content = content
    count = itemCount
    savesPosition = !isLive
  }

  /// Where the player is among the videos it loaded; nil until it has said.
  private var playlistPlace: (index: Int, isLast: Bool)? {
    if let playlistIndex, let playlistLength, playlistIndex >= 0, playlistLength > 0 {
      (playlistIndex, playlistIndex >= playlistLength - 1)
    } else {
      nil
    }
  }

  private func progress(ended: Bool, upload: ProgressUpload) -> PlaybackAction {
    .saveProgress(position: position, duration: duration, ended: ended, upload: upload)
  }

  /// Save the position of a video that has played.
  public func save(upload: ProgressUpload) -> [PlaybackAction] {
    guard tracking && savesPosition else { return [] }
    switch content {
    case .video:
      return [progress(ended: false, upload: upload)]
    case .playlist:
      if let video, failedIndex == nil, unplacedSince == nil {
        let progress = playlistProgress(
          index: playlistIndex ?? 0, count: playlistLength ?? 0, position: position,
          durationSeconds: duration)
        return [
          .saveProgress(
            position: position, duration: 0, ended: false, upload: upload,
            place: PlaylistPlace(video: video, progress: progress))
        ]
      } else {
        return []
      }
    }
  }

  /// The player reported where it is, `clock` seconds on any steady clock;
  /// for a playlist, `video` is the id of its playing video, at
  /// `playlistIndex` of the `playlistLength` the player loaded.
  public mutating func timeReported(
    position: Double, duration: Double, clock: Double, playlistIndex: Int? = nil,
    playlistLength: Int? = nil, video: String? = nil
  ) -> [PlaybackAction] {
    self.position = position
    self.duration = duration
    self.video = video
    self.playlistIndex = playlistIndex
    self.playlistLength = playlistLength
    guard playing else { return [] }
    if let last = lastRegularSave, clock - last >= Self.saveEvery {
      lastRegularSave = clock
      return save(upload: .later)
    } else {
      lastRegularSave = lastRegularSave ?? clock
      return []
    }
  }

  private mutating func finish() -> [PlaybackAction] {
    tracking = false
    if case .video = content, savesPosition {
      return [progress(ended: true, upload: .soon), .ended]
    } else {
      return [.markWatched, .ended]
    }
  }

  /// The playlist's player is ready, `clock` seconds on the clock of
  /// ``timeReported(position:duration:clock:playlistIndex:playlistLength:video:)``,
  /// with `videos` loaded: play the one at `start`.
  public mutating func ready(videos: [String], start: PlaylistStart, clock: Double)
    -> [PlaybackAction]
  {
    stage = .made
    count = videos.isEmpty ? count : videos.count
    // a video before the one the player was made with is passed over
    let start = start.index < madeAt ? PlaylistStart(index: madeAt, position: 0) : start
    if start.position > 0 || videos.isEmpty {
      // loadPlaylist reports no error when the video it starts at can't play
      let isWaitedFor = videos.isEmpty ? blankStarts >= Self.maxBlankStarts : isPatient
      silent = isWaitedFor ? nil : (start.index, videos.isEmpty, clock)
      return [.load(index: start.index, position: start.position)]
    } else {
      return [.play(index: start.index)]
    }
  }

  /// Have the player made again at the playlist's video at `index`. Only a
  /// player's first video is sure to report that it can't play, and after
  /// such a report the player takes no other video of its playlist.
  private mutating func remake(at index: Int) -> [PlaybackAction] {
    madeAt = index
    stage = .making
    silent = nil
    return [.remake(index: index)]
  }

  /// Start the playlist after the video its player was made with, which can't play.
  private mutating func startLater() -> [PlaybackAction] {
    badStarts += 1
    if madeAt + 1 < count ?? .max && badStarts < Self.maxBadStarts {
      return remake(at: madeAt + 1)
    } else {
      stage = .making
      silent = nil
      return giveUp()
    }
  }

  /// The item is over without having ended: unmarked, and with its saved position as it was.
  private mutating func giveUp() -> [PlaybackAction] {
    tracking = false
    unplacedSince = nil
    return [.ended]
  }

  /// The player reported an error, `clock` seconds on the clock of
  /// ``timeReported(position:duration:clock:playlistIndex:playlistLength:video:)``:
  /// a video that can't play is over, unmarked. A playlist goes on to its
  /// next video, and is over in the same way when there is none. When that is
  /// the video its player was made with, the player is made again at the next.
  public mutating func failed(
    clock: Double, playlistIndex: Int? = nil, playlistLength: Int? = nil
  ) -> [PlaybackAction] {
    switch content {
    case .video:
      return [.ended]
    case .playlist:
      switch stage {
      case .making:
        return []
      case .made:
        return startLater()
      case .reported:
        self.playlistIndex = playlistIndex
        self.playlistLength = playlistLength
        unplacedSince = unplacedSince ?? clock
        return skip()
      }
    }
  }

  /// Go on from the playlist's video that can't play, once however often its error is reported.
  private mutating func skip() -> [PlaybackAction] {
    guard let place = playlistPlace else { return [] }
    unplacedSince = nil
    if place.index == failedIndex {
      return []
    } else {
      failedIndex = place.index
      return place.isLast ? giveUp() : [.nextVideo]
    }
  }

  /// Time passed, to `clock`: a playlist whose video can't play is over once
  /// its player has not said for ``placeWait`` seconds which one that is, and
  /// a video that has reported nothing for ``silentWait`` seconds gets a new
  /// player.
  public mutating func timePassed(clock: Double) -> [PlaybackAction] {
    if let since = unplacedSince, clock - since >= Self.placeWait {
      return giveUp()
    } else if let silent, clock - silent.since >= Self.silentWait {
      isPatient = isPatient || !silent.isBlank
      blankStarts += silent.isBlank ? 1 : 0
      return remake(at: silent.index)
    } else {
      return []
    }
  }

  /// The item starts again in a new player, which reports its errors anew.
  public mutating func restarted() {
    playing = false
    failedIndex = nil
    unplacedSince = nil
    stage = .making
    madeAt = 0
    badStarts = 0
    silent = nil
    isPatient = false
    blankStarts = 0
  }

  /// The player changed state, at `position` of `duration` seconds; `video`
  /// is the id of a playlist's playing video.
  public mutating func stateChanged(
    state: Int, position: Double, duration: Double, playlistIndex: Int? = nil,
    playlistLength: Int? = nil, video: String? = nil
  ) -> [PlaybackAction] {
    if case .playlist = content {
      guard stage != .making else { return [] }
      stage = .reported
      silent = nil
    }
    self.position = position
    self.duration = duration
    self.video = video
    self.playlistIndex = playlistIndex
    self.playlistLength = playlistLength
    let wasPlaying = playing
    playing = state == YouTubePlayerState.playing
    tracking = tracking || playing
    if playing {
      failedIndex = nil
      unplacedSince = nil
    } else if unplacedSince != nil {
      return skip()
    } else if let place = playlistPlace, place.index != failedIndex {
      failedIndex = nil
    }
    let isOver: Bool
    switch content {
    case .video:
      isOver = true
    case .playlist:
      isOver = playlistPlace?.isLast == true && failedIndex == nil
    }
    if state == YouTubePlayerState.ended && isOver {
      return finish()
    } else if state == YouTubePlayerState.paused && wasPlaying {
      return save(upload: .soon)
    } else {
      return []
    }
  }
}
