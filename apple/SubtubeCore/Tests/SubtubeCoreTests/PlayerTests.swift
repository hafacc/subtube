import Testing

@testable import SubtubeCore

@Suite struct FormatDurationTests {
  @Test func formats() {
    #expect(formatDuration(0) == "0:00")
    #expect(formatDuration(59) == "0:59")
    #expect(formatDuration(65) == "1:05")
    #expect(formatDuration(600) == "10:00")
    #expect(formatDuration(3661) == "1:01:01")
    #expect(formatDuration(36000) == "10:00:00")
  }
}

@Suite struct PlaybackTests {
  private func progress(_ position: Double, ended: Bool = false, _ upload: ProgressUpload)
    -> PlaybackAction
  {
    .saveProgress(position: position, duration: 600, ended: ended, upload: upload)
  }

  @Test func nothingIsSavedBeforePlaybackStarts() {
    var playback = Playback(content: .video("a"))
    #expect(playback.timeReported(position: 0, duration: 600, clock: 0) == [])
    #expect(playback.save(upload: .soon) == [])
    #expect(playback.stateChanged(state: YouTubePlayerState.paused, position: 0, duration: 600) == [])
  }

  @Test func whilePlayingThePositionIsSavedOnTheDeviceEveryFiveSeconds() {
    var playback = Playback(content: .video("a"))
    #expect(playback.stateChanged(state: YouTubePlayerState.playing, position: 0, duration: 600) == [])
    #expect(playback.timeReported(position: 1, duration: 600, clock: 100) == [])
    #expect(playback.timeReported(position: 5, duration: 600, clock: 104) == [])
    #expect(playback.timeReported(position: 6, duration: 600, clock: 105) == [progress(6, .later)])
    #expect(playback.timeReported(position: 9, duration: 600, clock: 108) == [])
    #expect(playback.timeReported(position: 11, duration: 600, clock: 110) == [progress(11, .later)])
  }

  @Test func pausingAndLeavingSaveForDriveWithTheLastReportedPosition() {
    var playback = Playback(content: .video("a"))
    _ = playback.stateChanged(state: YouTubePlayerState.playing, position: 0, duration: 600)
    #expect(
      playback.stateChanged(state: YouTubePlayerState.paused, position: 30, duration: 600)
        == [progress(30, .soon)])
    #expect(playback.timeReported(position: 31, duration: 600, clock: 0) == [])
    #expect(playback.stateChanged(state: YouTubePlayerState.paused, position: 31, duration: 600) == [])
    #expect(playback.save(upload: .soon) == [progress(31, .soon)])
    #expect(playback.save(upload: .now) == [progress(31, .now)])
  }

  @Test func theEndMarksTheVideoAndNothingMoreIsSavedUntilItPlaysAgain() {
    var playback = Playback(content: .video("a"))
    _ = playback.stateChanged(state: YouTubePlayerState.playing, position: 0, duration: 600)
    #expect(
      playback.stateChanged(state: YouTubePlayerState.ended, position: 600, duration: 600)
        == [progress(600, ended: true, .soon), .ended])
    #expect(playback.save(upload: .soon) == [])
    _ = playback.stateChanged(state: YouTubePlayerState.playing, position: 20, duration: 600)
    #expect(playback.save(upload: .soon) == [progress(20, .soon)])
  }

  @Test func nothingIsSavedForALiveBroadcastWhichIsMarkedWhenItEnds() {
    var playback = Playback(content: .video("a"), isLive: true)
    _ = playback.stateChanged(state: YouTubePlayerState.playing, position: 0, duration: 0)
    #expect(playback.timeReported(position: 50, duration: 0, clock: 0) == [])
    #expect(playback.save(upload: .now) == [])
    #expect(
      playback.stateChanged(state: YouTubePlayerState.ended, position: 50, duration: 0)
        == [.markWatched, .ended])
  }

  @Test func aPlaylistSavesItsPlayingVideoHowFarIntoItAndThroughTheListWithNoLength() {
    var playback = Playback(content: .playlist("PL1"))
    _ = playback.stateChanged(
      state: YouTubePlayerState.playing, position: 0, duration: 60, playlistIndex: 1,
      playlistLength: 2, video: "b")
    #expect(
      playback.timeReported(
        position: 4, duration: 60, clock: 0, playlistIndex: 1, playlistLength: 2, video: "b")
        == [])
    #expect(
      playback.timeReported(
        position: 15, duration: 60, clock: 5, playlistIndex: 1, playlistLength: 2, video: "b")
        == [
          .saveProgress(
            position: 15, duration: 0, ended: false, upload: .later,
            place: PlaylistPlace(video: "b", progress: 0.625))
        ])
    #expect(
      playback.stateChanged(
        state: YouTubePlayerState.paused, position: 30, duration: 60, playlistIndex: 1,
        playlistLength: 2, video: "b") == [
          .saveProgress(
            position: 30, duration: 0, ended: false, upload: .soon,
            place: PlaylistPlace(video: "b", progress: 0.75))
        ])
  }

  @Test func aPlaylistWhoseVideoIsNotKnownSavesNothing() {
    var playback = Playback(content: .playlist("PL1"))
    _ = playback.stateChanged(
      state: YouTubePlayerState.playing, position: 0, duration: 60, playlistIndex: 0,
      playlistLength: 2)
    #expect(playback.save(upload: .soon) == [])
  }

  @Test func aPlaylistIsMarkedOnlyWhenItsLastVideoEnds() {
    var playback = Playback(content: .playlist("PL1"))
    _ = playback.stateChanged(
      state: YouTubePlayerState.playing, position: 0, duration: 60, playlistIndex: 0,
      playlistLength: 2, video: "a")
    #expect(
      playback.stateChanged(
        state: YouTubePlayerState.ended, position: 60, duration: 60, playlistIndex: 0,
        playlistLength: 2, video: "a") == [])
    #expect(
      playback.stateChanged(
        state: YouTubePlayerState.ended, position: 60, duration: 60, playlistIndex: 1,
        playlistLength: 2) == [.markWatched, .ended])
  }
}

@Suite struct PlaybackErrorTests {
  private static let unstarted = -1

  /// The player reports `state` at the video at `index` of a playlist of `ids`.
  private func report(
    _ playback: inout Playback, _ state: Int, at index: Int, of ids: [String],
    position: Double = 0
  ) -> [PlaybackAction] {
    playback.stateChanged(
      state: state, position: position, duration: 600, playlistIndex: index,
      playlistLength: ids.count, video: ids[index])
  }

  /// A playlist whose player is at the video at `index`, which hasn't started.
  private func playlist(_ ids: [String], at index: Int) -> Playback {
    var playback = Playback(content: .playlist("PL1"))
    _ = report(&playback, Self.unstarted, at: index, of: ids)
    return playback
  }

  @Test func aVideoIsOverUnmarked() {
    var playback = Playback(content: .video("a"))
    #expect(playback.failed(clock: 0) == [.ended])
  }

  @Test func aPlaylistGoesOnOnceHoweverOftenTheErrorIsRepeated() {
    let ids = ["a", "b", "c"]
    var playback = playlist(ids, at: 1)
    #expect(playback.failed(clock: 0, playlistIndex: 1, playlistLength: 3) == [.nextVideo])
    #expect(playback.failed(clock: 1, playlistIndex: 1, playlistLength: 3) == [])
    #expect(report(&playback, Self.unstarted, at: 1, of: ids) == [])
    #expect(playback.failed(clock: 2, playlistIndex: 1, playlistLength: 3) == [])
    #expect(playback.timePassed(clock: 100) == [])
  }

  @Test func aPlaylistGoesPastSeveralInARowAndIsOverUnmarkedAtTheLast() {
    let ids = ["a", "b", "c"]
    var playback = Playback(content: .playlist("PL1"))
    _ = report(&playback, YouTubePlayerState.playing, at: 0, of: ids)
    var actions: [PlaybackAction] = []
    for index in ids.indices {
      actions += report(&playback, Self.unstarted, at: index, of: ids)
      actions += playback.failed(clock: 0, playlistIndex: index, playlistLength: 3)
    }
    actions += playback.failed(clock: 1, playlistIndex: 2, playlistLength: 3)
    actions += report(&playback, YouTubePlayerState.ended, at: 2, of: ids)
    actions += playback.save(upload: .soon)
    #expect(actions == [.nextVideo, .nextVideo, .ended])
  }

  @Test func aPlaylistGoesOnAgainFromAVideoTheUserWentBackTo() {
    let ids = ["a", "b", "c"]
    var playback = playlist(ids, at: 1)
    _ = playback.failed(clock: 0, playlistIndex: 1, playlistLength: 3)
    _ = report(&playback, YouTubePlayerState.playing, at: 0, of: ids)
    _ = report(&playback, Self.unstarted, at: 1, of: ids)
    #expect(playback.failed(clock: 9, playlistIndex: 1, playlistLength: 3) == [.nextVideo])
  }

  @Test func aPlaylistGoesOnOnceItsPlayerSaysWhereItIs() {
    let ids = ["a", "b"]
    var playback = Playback(content: .playlist("PL1"))
    _ = playback.stateChanged(state: Self.unstarted, position: 0, duration: 0)
    #expect(playback.failed(clock: 0, playlistIndex: -1) == [])
    #expect(playback.timePassed(clock: 4) == [])
    #expect(report(&playback, Self.unstarted, at: 0, of: ids) == [.nextVideo])
    #expect(report(&playback, Self.unstarted, at: 0, of: ids) == [])
    #expect(playback.timePassed(clock: 100) == [])
  }

  @Test func aPlaylistWhosePlayerNeverSaysWhereItIsIsOverUnmarkedAfterAWait() {
    var playback = Playback(content: .playlist("PL1"))
    _ = playback.stateChanged(state: Self.unstarted, position: 0, duration: 0)
    #expect(playback.timePassed(clock: 9) == [])
    #expect(playback.failed(clock: 10) == [])
    #expect(playback.failed(clock: 12) == [])
    #expect(playback.timePassed(clock: 14.9) == [])
    #expect(playback.timePassed(clock: 15) == [.ended])
    #expect(playback.timePassed(clock: 30) == [])
  }

  @Test func aSkippedVideoIsNeverSavedAsThePlace() {
    let ids = ["a", "b", "c"]
    var playback = Playback(content: .playlist("PL1"))
    _ = report(&playback, YouTubePlayerState.playing, at: 0, of: ids)
    _ = report(&playback, Self.unstarted, at: 1, of: ids)
    _ = playback.failed(clock: 0, playlistIndex: 1, playlistLength: 3)
    #expect(playback.save(upload: .now) == [])
    _ = report(&playback, YouTubePlayerState.playing, at: 2, of: ids, position: 300)
    #expect(
      playback.save(upload: .now) == [
        .saveProgress(
          position: 300, duration: 0, ended: false, upload: .now,
          place: PlaylistPlace(video: "c", progress: 2.5 / 3))
      ])
  }

  @Test func aNewPlayerThatStartsAtTheSameVideoSkipsItAgain() {
    var playback = playlist(["a", "b"], at: 0)
    #expect(playback.failed(clock: 0, playlistIndex: 0, playlistLength: 2) == [.nextVideo])
    playback.restarted()
    #expect(playback.failed(clock: 8, playlistIndex: 0, playlistLength: 2) == [])
    #expect(playback.ready(videos: ["a", "b"], start: Self.beginning, clock: 9) == [.play(index: 0)])
    _ = report(&playback, Self.unstarted, at: 0, of: ["a", "b"])
    #expect(playback.failed(clock: 9, playlistIndex: 0, playlistLength: 2) == [.nextVideo])
  }

  @Test func aNewPlayerDoesNotInheritTheWait() {
    var playback = Playback(content: .playlist("PL1"))
    _ = playback.stateChanged(state: Self.unstarted, position: 0, duration: 0)
    _ = playback.failed(clock: 0)
    playback.restarted()
    #expect(playback.timePassed(clock: 100) == [])
  }

  private static let beginning = PlaylistStart(index: 0, position: 0)

  /// A playlist whose player reported an error for the first video, before any state.
  private func badFirst(itemCount: Int? = nil) -> (Playback, [PlaybackAction]) {
    var playback = Playback(content: .playlist("PL1"), itemCount: itemCount)
    _ = playback.ready(videos: [], start: Self.beginning, clock: 0)
    let actions = playback.failed(clock: 0)
    return (playback, actions)
  }

  @Test func aPlaylistWhoseFirstVideosCannotPlayIsMadeAgainAtEachNextOne() {
    var (playback, actions) = badFirst()
    #expect(actions == [.remake(index: 1)])
    #expect(playback.failed(clock: 1) == [])
    #expect(
      playback.ready(videos: [], start: Self.beginning, clock: 1)
        == [.load(index: 1, position: 0)])
    #expect(playback.failed(clock: 1) == [.remake(index: 2)])
    #expect(
      playback.ready(videos: ["a", "b", "c", "d"], start: Self.beginning, clock: 2)
        == [.play(index: 2)])
  }

  @Test func aPlaylistWhoseFirstVideoCannotPlayStartsWhereItWasLeft() {
    let ids = ["a", "b", "c"]
    var (playback, _) = badFirst()
    var other = playback
    #expect(
      playback.ready(videos: ids, start: PlaylistStart(index: 2, position: 0), clock: 1)
        == [.play(index: 2)])
    #expect(
      other.ready(videos: ids, start: PlaylistStart(index: 2, position: 40), clock: 1)
        == [.load(index: 2, position: 40)])
  }

  @Test func aPlaylistNoneOfWhoseVideosCanPlayIsOverUnmarked() {
    var (playback, actions) = badFirst(itemCount: 2)
    #expect(actions == [.remake(index: 1)])
    _ = playback.ready(videos: [], start: Self.beginning, clock: 1)
    #expect(playback.failed(clock: 1) == [.ended])
    #expect(playback.failed(clock: 1) == [])
    #expect(playback.timePassed(clock: 100) == [])
  }

  @Test func aPlaylistOfUnknownLengthIsOverAfter25VideosThatCannotPlay() {
    var (playback, actions) = badFirst()
    for _ in 1..<25 {
      _ = playback.ready(videos: [], start: Self.beginning, clock: 0)
      actions += playback.failed(clock: 0)
    }
    #expect(actions == (1..<25).map { .remake(index: $0) } + [.ended])
  }

  @Test func aVideoLeftPartwayThatReportsNothingGetsANewPlayerAndIsSkippedOnlyForAnError() {
    let ids = ["a", "b", "c"]
    let start = PlaylistStart(index: 1, position: 40)
    var playback = Playback(content: .playlist("PL1"))
    #expect(
      playback.ready(videos: ids, start: start, clock: 0) == [.load(index: 1, position: 40)])
    #expect(playback.timePassed(clock: 9) == [])
    #expect(playback.timePassed(clock: 10) == [.remake(index: 1)])
    #expect(report(&playback, YouTubePlayerState.playing, at: 1, of: ids) == [])
    #expect(playback.timePassed(clock: 60) == [])
    #expect(
      playback.ready(videos: ids, start: start, clock: 60) == [.load(index: 1, position: 40)])
    #expect(playback.timePassed(clock: 1000) == [])
    #expect(playback.failed(clock: 1000) == [.remake(index: 2)])
    #expect(playback.ready(videos: ids, start: start, clock: 1001) == [.play(index: 2)])
  }

  @Test func aPlayerWithoutThePlaylistsVideosThatReportsNothingIsMadeAgainThreeTimes() {
    var playback = Playback(content: .playlist("PL1"))
    var actions: [PlaybackAction] = []
    for attempt in 0..<5 {
      let clock = Double(attempt) * 100
      _ = playback.ready(videos: [], start: Self.beginning, clock: clock)
      actions += playback.timePassed(clock: clock + 10)
    }
    #expect(actions == Array(repeating: .remake(index: 0), count: 3))
  }

  @Test func aVideoLeftPartwayThatReportsAnythingKeepsItsPlayer() {
    let ids = ["a", "b"]
    var playback = Playback(content: .playlist("PL1"))
    _ = playback.ready(videos: ids, start: PlaylistStart(index: 1, position: 40), clock: 0)
    _ = report(&playback, Self.unstarted, at: 1, of: ids)
    #expect(playback.timePassed(clock: 100) == [])
  }
}

@Suite struct PlayerPlaceTests {
  private func video(_ id: String) -> FeedItem {
    .video(
      Video(
        videoId: id, channelId: "UC1", channelTitle: "", title: id, description: "",
        publishedAt: "", thumbnail: "", durationSeconds: 60, liveStatus: .normal, isShort: false,
        categoryId: ""))
  }

  @Test func theMinimizedPlayerIsNeverSmallerThanYouTubeAllows() {
    for viewWidth in stride(from: 0.0, through: 1400.0, by: 7.0) {
      let (width, height) = minimizedPlayerSize(viewWidth: viewWidth)
      #expect(width >= minimumPlayerSide && width <= minimizedPlayerWidth)
      #expect(height >= minimumPlayerSide)
    }
    let (width, height) = minimizedPlayerSize(viewWidth: 402)
    #expect(width == 356 && height == 200)
  }

  @Test func theNextItemComesFromTheListThePlayerWasStartedFrom() {
    let queue = PlayQueue(items: ["a", "b", "c"].map(video), mode: .unwatched)
    #expect(nextInQueue(queue, after: "a", watched: ["b"], autoplay: true)?.id == "c")
    #expect(nextInQueue(queue, after: "a", watched: [], autoplay: false) == nil)
    #expect(nextInQueue(queue, after: "c", watched: [], autoplay: true) == nil)
    let watchedList = PlayQueue(items: queue.items, mode: .watched)
    #expect(nextInQueue(watchedList, after: "a", watched: [], autoplay: true) == nil)
  }

  @Test func aCardThatIsNotShowingHandsTheNextItemToTheMinimizedPlayer() {
    #expect(endOutcome(place: .card, hasNext: true, nextCardShowing: false) == .next(.minimized))
    #expect(endOutcome(place: .card, hasNext: true, nextCardShowing: true) == .next(.card))
    #expect(endOutcome(place: .large, hasNext: false, nextCardShowing: false) == .stay)
    #expect(endOutcome(place: .minimized, hasNext: false, nextCardShowing: false) == .stay)
    #expect(endOutcome(place: .card, hasNext: false, nextCardShowing: true) == .close)
  }
}

@Suite struct MarkFromTheBarTests {
  @Test func aMarkFillsTheBarAndAnUnmarkEmptiesIt() {
    let played = playedEntry(nil, now: 1, position: 120, ended: false)
    let partly = progressFraction(played, durationSeconds: 600) ?? 0
    #expect(partly > 0 && partly < 1)
    let marked = markedEntry(played, now: 2, watched: true)
    #expect(isWatched(marked, durationSeconds: 600))
    #expect(progressFraction(marked, durationSeconds: 600) == 1)
    let unmarked = markedEntry(marked, now: 3, watched: false)
    #expect(!isWatched(unmarked, durationSeconds: 600))
    #expect((progressFraction(unmarked, durationSeconds: 600) ?? 0) == 0)
    #expect(resumePosition(unmarked, durationSeconds: 600) == 0)
  }
}
