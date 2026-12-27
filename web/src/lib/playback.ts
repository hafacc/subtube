import {
  type PlaylistPlace,
  type PlaylistStart,
  playlistProgress,
} from "./progress";
import type { RouteItem } from "./router";
import type { FeedItem } from "./types";
import type { VideoData, YouTubePlayer } from "./youtube-player";

/** What a playing item reads from and saves to the feed. */
export interface PlaybackFeed {
  /** Save how far a video has been played, or a playlist's video, with its `place` in the playlist. */
  recordProgress(
    id: string,
    position: number,
    playerDuration: number,
    ended: boolean,
    upload: "later" | "soon" | "now",
    place?: PlaylistPlace,
  ): void;
  /** Mark a video or playlist watched. */
  setWatched(id: string, isWatched: boolean): void;
  /** Where a video starts when opened, in seconds. */
  resumeAt(id: string): number;
  /** Where a playlist starts when opened, among the `videos` its player loaded. */
  playlistStart(id: string, videos: readonly string[]): PlaylistStart;
  /** A loaded item by id. */
  findItem(id: string): FeedItem | undefined;
}

/** The player states playback reacts to, as `YT.PlayerState` numbers them. */
export interface PlaybackStates {
  /** playing */
  PLAYING: number;
  /** paused */
  PAUSED: number;
  /** the video ended */
  ENDED: number;
}

/** How many videos that can't play a playlist's start looks past before the playlist is over. */
const MAX_BAD_STARTS = 25;

/** How many ticks a playlist's loading video may go unreported before its player is made again. */
const SILENT_TICKS = 2;

/** How many players that come without their playlist's videos and report nothing are made again. */
const MAX_BLANK_STARTS = 3;

/**
 * One item in one player, wherever the player is drawn: starts a video, or a
 * playlist's video, where it was left, saves its position as it plays, and
 * marks it watched at the player's reported end.
 *
 * Nothing is saved for a live broadcast; a playlist is marked when its last
 * video ends. `onended` runs once the item is over, which a video the player
 * refuses to play is at once; a playlist skips such a video ({@link failed}).
 * `onremake` asks for a new player in place of this one, made with
 * {@link playerVars} as they are by then.
 */
export class Playback {
  /** what the player last reported about its video */
  videoData: VideoData | null = null;
  private readonly item: RouteItem;
  private readonly feed: PlaybackFeed;
  private readonly states: PlaybackStates;
  private readonly onended: () => void;
  private readonly ontoggle: () => void;
  private readonly onremake: () => void;
  private player: YouTubePlayer | null = null;
  private playing = false;
  // the last of playing and paused the player reported; buffering between them doesn't count
  private settled: "playing" | "paused" | null = null;
  private covered = false;
  // paused by `cover`, to play again once nothing covers the player
  private held = false;
  // the next pause or play the player reports is this class's doing
  private ownToggle = false;
  // from the first time the video plays until it ends: while set, its position is worth saving
  private tracking = false;
  // the place in the playlist of the video that can't play, until another one is there
  private failedIndex: number | null = null;
  // a playlist's video can't play, and the player hasn't said which one
  private failedUnplaced = false;
  // the place in the playlist of the video the player is made with
  private madeAt = 0;
  private badStarts = 0;
  // how many videos the player loaded; null until it has said
  private count: number | null = null;
  // the player has changed state, so its playlist is loaded
  private reported = false;
  // a video whose loading reports nothing if it can't play, until something is reported
  private silent: { index: number; isBlank: boolean; ticks: number } | null =
    null;
  // made again for reporting nothing: a video that is only slow is then waited for
  private patient = false;
  private blankStarts = 0;

  /**
   * Playback of `item`, before its player exists. `ontoggle` runs when the
   * video is paused, or played again after a pause, by anyone but
   * {@link cover}. `onremake` must remove the player, make another and pass
   * on nothing more from the old one.
   */
  constructor(
    item: RouteItem,
    feed: PlaybackFeed,
    states: PlaybackStates,
    onended: () => void,
    ontoggle: () => void = () => undefined,
    onremake: () => void = () => undefined,
  ) {
    this.item = item;
    this.feed = feed;
    this.states = states;
    this.onended = onended;
    this.ontoggle = ontoggle;
    this.onremake = onremake;
  }

  /**
   * Say whether something covers the player: a covered player is paused, and
   * one this paused plays again once nothing covers it.
   */
  cover(covered: boolean): void {
    this.covered = covered;
    if (covered && this.playing) {
      this.hold();
    } else if (!covered && this.held) {
      this.held = false;
      this.ownToggle = true;
      this.player?.playVideo();
    }
  }

  private hold(): void {
    this.held = true;
    this.ownToggle = true;
    this.player?.pauseVideo();
  }

  /** The options the player is made with. */
  get playerVars(): Record<string, string | number> {
    // a playlist is only cued here, so `ready` can read its videos and start
    // at the one that was playing
    if (this.item.kind === "playlist") {
      return {
        rel: 0,
        fs: 1,
        listType: "playlist",
        list: this.item.id,
        // counted from 1
        ...(this.madeAt > 0 ? { index: this.madeAt + 1 } : {}),
      };
    } else {
      return { rel: 0, fs: 1 };
    }
  }

  /** The player is ready: start a video, or a playlist's video, where it was left. */
  ready(player: YouTubePlayer): void {
    this.player = player;
    this.reported = false;
    if (this.item.kind === "video") {
      // unlike a list of one, this reports a video that can't play
      player.loadVideoById({
        videoId: this.item.id,
        startSeconds: this.feed.resumeAt(this.item.id),
      });
    } else {
      const videos = player.getPlaylist() ?? [];
      this.count = videos.length > 0 ? videos.length : this.count;
      const start = this.feed.playlistStart(this.item.id, videos);
      // a video before the one the player was made with is passed over
      const { index, position } =
        start.index < this.madeAt ? { index: this.madeAt, position: 0 } : start;
      if (position > 0 || videos.length === 0) {
        player.loadPlaylist({
          list: this.item.id,
          listType: "playlist",
          index,
          startSeconds: position,
        });
        // loadPlaylist reports no error when the video it starts at can't play
        const isBlank = videos.length === 0;
        const isWaitedFor = isBlank
          ? this.blankStarts >= MAX_BLANK_STARTS
          : this.patient;
        this.silent = isWaitedFor ? null : { index, isBlank, ticks: 0 };
      } else {
        player.playVideoAt(index);
      }
    }
  }

  /**
   * Have the player made again at the playlist's video at `index`. Only a
   * player's first video is sure to report that it can't play, and after such
   * a report the player takes no other video of its playlist.
   */
  private remake(index: number): void {
    this.madeAt = index;
    this.player = null;
    this.silent = null;
    this.onremake();
  }

  /** Where the player is among the videos it loaded; null until it has said. */
  private playlistPlace(
    player: YouTubePlayer,
  ): { index: number; isLast: boolean } | null {
    const count = player.getPlaylist()?.length ?? 0;
    const index = player.getPlaylistIndex();
    return count > 0 && index >= 0
      ? { index, isLast: index >= count - 1 }
      : null;
  }

  /** Whether the position is saved: not for a live broadcast. */
  private savesPosition(): boolean {
    const entry = this.feed.findItem(this.item.id);
    return !(entry?.kind === "video" && entry.liveStatus === "live");
  }

  /** Save the position of a video that has played; `upload` as in {@link PlaybackFeed.recordProgress}. */
  save(upload: "later" | "soon" | "now"): void {
    if (this.player && this.tracking && this.savesPosition()) {
      if (this.item.kind === "video") {
        this.feed.recordProgress(
          this.item.id,
          this.player.getCurrentTime(),
          this.player.getDuration(),
          false,
          upload,
        );
      } else {
        const video = this.player.getVideoData().video_id;
        if (video && this.failedIndex === null && !this.failedUnplaced) {
          const position = this.player.getCurrentTime();
          const progress = playlistProgress(
            this.player.getPlaylistIndex(),
            this.player.getPlaylist()?.length ?? 0,
            position,
            this.player.getDuration(),
          );
          // a playlist has no length, so its video's is not passed as one
          this.feed.recordProgress(this.item.id, position, 0, false, upload, {
            video,
            progress,
          });
        }
      }
    }
  }

  /** The regular save while playing, kept on this device only. */
  tick(): void {
    if (this.playing) {
      this.save("later");
    } else if (this.failedUnplaced) {
      // a playlist that can't be loaded has no place to report
      this.failedUnplaced = false;
      this.giveUp();
    } else if (this.silent) {
      this.silent.ticks += 1;
      if (this.silent.ticks >= SILENT_TICKS) {
        this.patient ||= !this.silent.isBlank;
        this.blankStarts += this.silent.isBlank ? 1 : 0;
        this.remake(this.silent.index);
      }
    }
  }

  private finish(player: YouTubePlayer): void {
    this.tracking = false;
    if (this.item.kind === "video" && this.savesPosition()) {
      this.feed.recordProgress(
        this.item.id,
        player.getCurrentTime(),
        player.getDuration(),
        true,
        "soon",
      );
    } else {
      this.feed.setWatched(this.item.id, true);
    }
    this.onended();
  }

  /** The item is over without having ended: unmarked, and with its saved position as it was. */
  private giveUp(): void {
    this.tracking = false;
    this.onended();
  }

  /**
   * The player reported an error: a video that can't play is over, unmarked
   * and with its saved position as it was. A playlist goes on to its next
   * video, and is over in the same way when there is none. When that is the
   * video its player was made with, the player is made again at the next one.
   */
  failed(): void {
    if (this.item.kind === "video") {
      this.giveUp();
    } else if (this.player && this.reported) {
      this.skip(this.player);
    } else if (this.player) {
      this.startLater();
    }
  }

  /** Start the playlist after the video its player was made with, which can't play. */
  private startLater(): void {
    const entry = this.feed.findItem(this.item.id);
    const listed = entry?.kind === "playlist" ? entry.itemCount : null;
    // the player doesn't say how many videos there are until one can play
    const count = this.count ?? listed ?? Number.POSITIVE_INFINITY;
    this.badStarts += 1;
    if (this.madeAt + 1 < count && this.badStarts < MAX_BAD_STARTS) {
      this.remake(this.madeAt + 1);
    } else {
      this.player = null;
      this.silent = null;
      this.giveUp();
    }
  }

  /** Go on from the playlist's video that can't play, once however often its error is reported. */
  private skip(player: YouTubePlayer): void {
    const place = this.playlistPlace(player);
    this.failedUnplaced = place === null;
    if (place && place.index !== this.failedIndex) {
      this.failedIndex = place.index;
      if (place.isLast) {
        this.giveUp();
      } else {
        player.nextVideo();
      }
    }
  }

  /** The player changed state. */
  stateChanged(state: number, player: YouTubePlayer): void {
    this.player = player;
    this.reported = true;
    this.silent = null;
    const wasPlaying = this.playing;
    this.playing = state === this.states.PLAYING;
    this.tracking ||= this.playing;
    if (this.playing || state === this.states.PAUSED) {
      const settled = this.playing ? "playing" : "paused";
      const toggled = this.settled !== null && this.settled !== settled;
      this.settled = settled;
      if (this.ownToggle) {
        this.ownToggle = false;
      } else if (toggled) {
        this.ontoggle();
      }
      if (this.playing && this.covered) {
        this.hold();
      } else if (this.playing) {
        this.held = false;
      }
    }
    this.videoData = player.getVideoData();
    const place = this.playlistPlace(player);
    if (this.playing) {
      this.failedIndex = null;
      this.failedUnplaced = false;
    } else if (this.failedUnplaced) {
      this.skip(player);
    } else if (place && place.index !== this.failedIndex) {
      this.failedIndex = null;
    }
    const isOver =
      this.item.kind === "video" ||
      (place?.isLast === true && this.failedIndex === null);
    if (state === this.states.ENDED && isOver) {
      this.finish(player);
    } else if (state === this.states.PAUSED && wasPlaying) {
      this.save("soon");
    }
  }
}
