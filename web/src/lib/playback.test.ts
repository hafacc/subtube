import { describe, expect, test } from "bun:test";
import { Playback, type PlaybackFeed } from "./playback";
import type { RouteItem } from "./router";
import type { FeedItem, LiveStatus } from "./types";
import type { YouTubePlayer } from "./youtube-player";

const STATES = { PLAYING: 1, PAUSED: 2, ENDED: 0 };

type Call =
  | { load: string; start: number }
  | { list: string; index: number; start: number }
  | {
      id: string;
      position: number;
      ended: boolean;
      upload: string;
      place?: { video: string; progress: number };
      duration?: number;
    }
  | { marked: string }
  | "ended"
  | "toggled"
  | "pause"
  | "play"
  | "next"
  | { remake: string | number | undefined }
  | { at: number };

/** A playback of `item` over a fake player and feed, with everything it did in order. */
function playing(
  item: RouteItem,
  options: {
    resumeAt?: number;
    liveStatus?: LiveStatus;
    playlist?: string[];
    playlistStart?: { index: number; position: number };
    itemCount?: number;
  } = {},
): {
  playback: Playback;
  player: YouTubePlayer & {
    time: number;
    index: number;
    videos: string[] | null;
  };
  calls: Call[];
} {
  const calls: Call[] = [];
  const entry: FeedItem = {
    kind: "video",
    videoId: item.id,
    channelId: "UC1",
    channelTitle: "Chan",
    title: item.id,
    description: "",
    publishedAt: "2026-01-01T00:00:00Z",
    thumbnail: "",
    liveStatus: options.liveStatus,
  };
  const playlistEntry: FeedItem = {
    kind: "playlist",
    playlistId: item.id,
    channelId: "UC1",
    channelTitle: "Chan",
    title: item.id,
    description: "",
    publishedAt: "2026-01-01T00:00:00Z",
    thumbnail: "",
    itemCount: options.itemCount ?? 0,
  };
  const feed: PlaybackFeed = {
    recordProgress: (id, position, duration, ended, upload, place) => {
      if (place === undefined) {
        calls.push({ id, position, ended, upload });
      } else {
        calls.push({ id, position, ended, upload, place, duration });
      }
    },
    setWatched: (id) => {
      calls.push({ marked: id });
    },
    resumeAt: () => options.resumeAt ?? 0,
    playlistStart: () => options.playlistStart ?? { index: 0, position: 0 },
    findItem: () => {
      if (item.kind === "video") {
        return entry;
      } else {
        return options.itemCount === undefined ? undefined : playlistEntry;
      }
    },
  };
  const player = {
    time: 0,
    index: 0,
    videos: options.playlist ?? null,
    destroy: () => undefined,
    pauseVideo: () => {
      calls.push("pause");
    },
    playVideo: () => {
      calls.push("play");
    },
    playVideoAt: (index: number) => {
      calls.push({ at: index });
    },
    nextVideo: () => {
      calls.push("next");
    },
    getIframe: () => {
      throw new Error("no iframe in tests");
    },
    loadVideoById: (video: { videoId: string; startSeconds: number }) => {
      calls.push({ load: video.videoId, start: video.startSeconds });
    },
    loadPlaylist: (playlist: {
      list: string;
      index: number;
      startSeconds: number;
    }) => {
      calls.push({
        list: playlist.list,
        index: playlist.index,
        start: playlist.startSeconds,
      });
    },
    getCurrentTime: () => player.time,
    getDuration: () => 600,
    getVideoData: () => ({
      video_id: options.playlist?.[player.index] ?? item.id,
      title: "Title",
    }),
    getPlaylist: () => player.videos,
    getPlaylistIndex: () => player.index,
  };
  const playback: Playback = new Playback(
    item,
    feed,
    STATES,
    () => {
      calls.push("ended");
    },
    () => {
      calls.push("toggled");
    },
    () => {
      calls.push({ remake: playback.playerVars.index });
    },
  );
  return { playback, player, calls };
}

const VIDEO: RouteItem = { kind: "video", id: "v1" };
const PLAYLIST: RouteItem = { kind: "playlist", id: "PL1" };

describe("Playback of a video", () => {
  test("starts where it was left", () => {
    const { playback, player, calls } = playing(VIDEO, { resumeAt: 42 });
    playback.ready(player);
    expect(calls).toEqual([{ load: "v1", start: 42 }]);
  });

  test("saves nothing before it has played", () => {
    const { playback, player, calls } = playing(VIDEO);
    playback.ready(player);
    playback.tick();
    playback.save("soon");
    expect(calls).toEqual([{ load: "v1", start: 0 }]);
  });

  test("saves on this device while playing and uploads on pause", () => {
    const { playback, player, calls } = playing(VIDEO);
    playback.stateChanged(STATES.PLAYING, player);
    player.time = 5;
    playback.tick();
    player.time = 7;
    playback.stateChanged(STATES.PAUSED, player);
    playback.tick();
    expect(calls).toEqual([
      { id: "v1", position: 5, ended: false, upload: "later" },
      "toggled",
      { id: "v1", position: 7, ended: false, upload: "soon" },
    ]);
  });

  test("a pause that follows no playing saves nothing", () => {
    const { playback, player, calls } = playing(VIDEO);
    playback.stateChanged(STATES.PAUSED, player);
    expect(calls).toEqual([]);
  });

  test("the end marks it, runs onended, and stops later saves", () => {
    const { playback, player, calls } = playing(VIDEO);
    playback.stateChanged(STATES.PLAYING, player);
    player.time = 600;
    playback.stateChanged(STATES.ENDED, player);
    playback.save("soon");
    expect(calls).toEqual([
      { id: "v1", position: 600, ended: true, upload: "soon" },
      "ended",
    ]);
  });

  test("a live broadcast saves no position and is marked at its end", () => {
    const { playback, player, calls } = playing(VIDEO, { liveStatus: "live" });
    playback.stateChanged(STATES.PLAYING, player);
    playback.tick();
    playback.stateChanged(STATES.ENDED, player);
    expect(calls).toEqual([{ marked: "v1" }, "ended"]);
  });

  test("keeps what the player reports about its video", () => {
    const { playback, player } = playing(VIDEO);
    playback.stateChanged(STATES.PLAYING, player);
    expect(playback.videoData).toEqual({ video_id: "v1", title: "Title" });
  });
});

describe("Playback under a cover", () => {
  // a live broadcast saves no position, so only the cover's own calls show
  const LIVE = { liveStatus: "live" } as const;
  const BUFFERING = 3;

  test("pauses a playing video and plays it again once uncovered", () => {
    const { playback, player, calls } = playing(VIDEO, LIVE);
    playback.stateChanged(STATES.PLAYING, player);
    playback.cover(true);
    playback.stateChanged(STATES.PAUSED, player);
    playback.cover(false);
    playback.stateChanged(STATES.PLAYING, player);
    expect(calls).toEqual(["pause", "play"]);
  });

  test("leaves a video the user paused alone", () => {
    const { playback, player, calls } = playing(VIDEO, LIVE);
    playback.stateChanged(STATES.PLAYING, player);
    playback.stateChanged(STATES.PAUSED, player);
    playback.cover(true);
    playback.cover(false);
    expect(calls).toEqual(["toggled"]);
  });

  test("pauses a video that starts while covered", () => {
    const { playback, player, calls } = playing(VIDEO, LIVE);
    playback.cover(true);
    playback.stateChanged(STATES.PLAYING, player);
    playback.stateChanged(STATES.PAUSED, player);
    playback.cover(false);
    expect(calls).toEqual(["pause", "play"]);
  });

  test("reports a pause and a play that are not its own", () => {
    const { playback, player, calls } = playing(VIDEO, LIVE);
    playback.stateChanged(STATES.PLAYING, player);
    playback.stateChanged(STATES.PAUSED, player);
    playback.stateChanged(BUFFERING, player);
    playback.stateChanged(STATES.PLAYING, player);
    playback.stateChanged(BUFFERING, player);
    playback.stateChanged(STATES.PLAYING, player);
    expect(calls).toEqual(["toggled", "toggled"]);
  });

  test("the first play is not reported", () => {
    const { playback, player, calls } = playing(VIDEO, LIVE);
    playback.stateChanged(BUFFERING, player);
    playback.stateChanged(STATES.PLAYING, player);
    expect(calls).toEqual([]);
  });
});

describe("Playback the player reports an error for", () => {
  const UNSTARTED = -1;

  test("a video is over, unmarked, and nothing more is saved", () => {
    const { playback, player, calls } = playing(VIDEO);
    playback.ready(player);
    playback.stateChanged(STATES.PLAYING, player);
    calls.length = 0;
    playback.failed();
    playback.save("soon");
    expect(calls).toEqual(["ended"]);
  });

  /** A playlist whose player is at the video at `index`, which hasn't started. */
  function playlistAt(
    playlist: string[],
    index: number,
  ): ReturnType<typeof playing> {
    const made = playing(PLAYLIST, { playlist });
    made.playback.ready(made.player);
    made.player.index = index;
    made.playback.stateChanged(UNSTARTED, made.player);
    made.calls.length = 0;
    return made;
  }

  test("a playlist goes on to its next video", () => {
    const { playback, calls } = playlistAt(["a", "b", "c"], 1);
    playback.failed();
    expect(calls).toEqual(["next"]);
  });

  test("a playlist goes on once when the same video's error is repeated", () => {
    const { playback, player, calls } = playlistAt(["a", "b", "c"], 0);
    playback.failed();
    playback.failed();
    playback.stateChanged(UNSTARTED, player);
    playback.failed();
    expect(calls).toEqual(["next"]);
  });

  test("a playlist goes past several in a row and is over, unmarked, at the last", () => {
    const { playback, player, calls } = playlistAt(["a", "b", "c"], 0);
    for (const index of [0, 1, 2]) {
      player.index = index;
      playback.stateChanged(UNSTARTED, player);
      playback.failed();
    }
    playback.failed();
    playback.stateChanged(STATES.ENDED, player);
    playback.save("soon");
    expect(calls).toEqual(["next", "next", "ended"]);
  });

  test("a playlist goes on again from a video the user went back to", () => {
    const { playback, player, calls } = playlistAt(["a", "b", "c"], 1);
    playback.failed();
    player.index = 0;
    playback.stateChanged(STATES.PLAYING, player);
    player.index = 1;
    playback.stateChanged(UNSTARTED, player);
    playback.failed();
    expect(calls).toEqual(["next", "next"]);
  });

  test("a playlist goes on once its player says where it is", () => {
    const { playback, player, calls } = playing(PLAYLIST);
    playback.ready(player);
    player.index = -1;
    playback.stateChanged(UNSTARTED, player);
    calls.length = 0;
    playback.failed();
    expect(calls).toEqual([]);
    player.videos = ["a", "b"];
    player.index = 0;
    playback.stateChanged(UNSTARTED, player);
    playback.stateChanged(UNSTARTED, player);
    playback.tick();
    expect(calls).toEqual(["next"]);
  });

  test("a playlist whose player never says where it is is over at the next tick, unmarked", () => {
    const { playback, player, calls } = playing(PLAYLIST);
    playback.ready(player);
    player.index = -1;
    playback.stateChanged(UNSTARTED, player);
    calls.length = 0;
    playback.failed();
    playback.tick();
    playback.tick();
    expect(calls).toEqual(["ended"]);
  });

  /** A playlist whose player reported an error for the first video, before any state. */
  function badFirst(
    options: Parameters<typeof playing>[1] = {},
  ): ReturnType<typeof playing> {
    const made = playing(PLAYLIST, options);
    made.player.videos = null;
    made.playback.ready(made.player);
    made.calls.length = 0;
    made.playback.failed();
    return made;
  }

  test("a playlist whose first videos can't play is made again at each next one", () => {
    const { playback, player, calls } = badFirst();
    playback.failed();
    playback.ready(player);
    playback.failed();
    expect(calls).toEqual([
      { remake: 2 },
      { list: "PL1", index: 1, start: 0 },
      { remake: 3 },
    ]);
    calls.length = 0;
    player.videos = ["a", "b", "c", "d"];
    playback.ready(player);
    expect(calls).toEqual([{ at: 2 }]);
  });

  test("a playlist whose first video can't play starts where it was left", () => {
    for (const position of [0, 40]) {
      const { playback, player, calls } = badFirst({
        playlistStart: { index: 2, position },
      });
      calls.length = 0;
      player.videos = ["a", "b", "c"];
      playback.ready(player);
      expect(calls).toEqual([
        position === 0 ? { at: 2 } : { list: "PL1", index: 2, start: 40 },
      ]);
    }
  });

  test("a playlist none of whose videos can play is over, unmarked", () => {
    const { playback, player, calls } = badFirst({ itemCount: 2 });
    playback.ready(player);
    playback.failed();
    playback.failed();
    playback.tick();
    playback.tick();
    playback.tick();
    expect(calls).toEqual([
      { remake: 2 },
      { list: "PL1", index: 1, start: 0 },
      "ended",
    ]);
  });

  test("a playlist of unknown length is over after 25 videos that can't play", () => {
    const { playback, player, calls } = badFirst();
    for (let attempt = 0; attempt < 24; attempt += 1) {
      playback.ready(player);
      playback.failed();
    }
    expect(calls.filter((call) => call === "ended").length).toBe(1);
    expect(
      calls.filter((call) => typeof call === "object" && "remake" in call)
        .length,
    ).toBe(24);
  });

  test("a video left partway that reports nothing gets a new player, and is skipped only for an error", () => {
    const { playback, player, calls } = playing(PLAYLIST, {
      playlist: ["a", "b", "c"],
      playlistStart: { index: 1, position: 40 },
    });
    const resumed = { list: "PL1", index: 1, start: 40 };
    playback.ready(player);
    playback.tick();
    expect(calls).toEqual([resumed]);
    playback.tick();
    expect(calls).toEqual([resumed, { remake: 2 }]);
    playback.tick();
    playback.ready(player);
    for (let count = 0; count < 5; count += 1) {
      playback.tick();
    }
    expect(calls).toEqual([resumed, { remake: 2 }, resumed]);
    playback.failed();
    playback.ready(player);
    expect(calls.slice(3)).toEqual([{ remake: 3 }, { at: 2 }]);
  });

  test("a player that comes without the playlist's videos and reports nothing is made again, three times", () => {
    const { playback, player, calls } = playing(PLAYLIST);
    for (let attempt = 0; attempt < 5; attempt += 1) {
      playback.ready(player);
      playback.tick();
      playback.tick();
    }
    expect(
      calls.filter((call) => typeof call === "object" && "remake" in call)
        .length,
    ).toBe(3);
  });

  test("a video left partway that reports anything keeps its player", () => {
    const { playback, player, calls } = playing(PLAYLIST, {
      playlist: ["a", "b"],
      playlistStart: { index: 1, position: 40 },
    });
    playback.ready(player);
    playback.tick();
    playback.stateChanged(UNSTARTED, player);
    playback.tick();
    playback.tick();
    expect(calls).toEqual([{ list: "PL1", index: 1, start: 40 }]);
  });

  test("a playlist keeps the place it had before the skipped video", () => {
    const { playback, player, calls } = playlistAt(["a", "b", "c"], 0);
    playback.stateChanged(STATES.PLAYING, player);
    player.index = 1;
    playback.stateChanged(UNSTARTED, player);
    playback.failed();
    playback.save("now");
    expect(calls).toEqual(["next"]);
    player.index = 2;
    playback.stateChanged(STATES.PLAYING, player);
    player.time = 300;
    playback.save("now");
    expect(calls.slice(1)).toEqual([
      {
        id: "PL1",
        position: 300,
        ended: false,
        upload: "now",
        place: { video: "c", progress: (2 + 0.5) / 3 },
        duration: 0,
      },
    ]);
  });
});

describe("Playback of a playlist", () => {
  test("has the player cue its own list, then starts at its first video", () => {
    const { playback, player, calls } = playing(PLAYLIST, {
      playlist: ["a", "b"],
    });
    expect(playback.playerVars).toMatchObject({
      listType: "playlist",
      list: "PL1",
    });
    expect(playback.playerVars.autoplay).toBeUndefined();
    playback.ready(player);
    expect(calls).toEqual([{ at: 0 }]);
  });

  test("starts at a video that was left at its start in a way that reports an error", () => {
    const { playback, player, calls } = playing(PLAYLIST, {
      playlist: ["a", "b"],
      playlistStart: { index: 1, position: 0 },
    });
    playback.ready(player);
    expect(calls).toEqual([{ at: 1 }]);
  });

  test("has the player load its list when it has none yet", () => {
    const { playback, player, calls } = playing(PLAYLIST);
    playback.ready(player);
    expect(calls).toEqual([{ list: "PL1", index: 0, start: 0 }]);
  });

  test("starts at the video that was playing, where it was left", () => {
    const { playback, player, calls } = playing(PLAYLIST, {
      playlist: ["a", "b"],
      playlistStart: { index: 1, position: 42 },
    });
    playback.ready(player);
    expect(calls).toEqual([{ list: "PL1", index: 1, start: 42 }]);
  });

  test("saves its playing video, how far into it and through the list, with no length", () => {
    const { playback, player, calls } = playing(PLAYLIST, {
      playlist: ["a", "b"],
    });
    player.index = 1;
    playback.stateChanged(STATES.PLAYING, player);
    player.time = 150;
    playback.tick();
    player.time = 300;
    playback.stateChanged(STATES.PAUSED, player);
    expect(calls).toEqual([
      {
        id: "PL1",
        position: 150,
        ended: false,
        upload: "later",
        place: { video: "b", progress: 0.625 },
        duration: 0,
      },
      "toggled",
      {
        id: "PL1",
        position: 300,
        ended: false,
        upload: "soon",
        place: { video: "b", progress: 0.75 },
        duration: 0,
      },
    ]);
  });

  test("is marked only when its last video ends", () => {
    const { playback, player, calls } = playing(PLAYLIST, {
      playlist: ["a", "b"],
    });
    playback.stateChanged(STATES.ENDED, player);
    expect(calls).toEqual([]);
    player.index = 1;
    playback.stateChanged(STATES.ENDED, player);
    expect(calls).toEqual([{ marked: "PL1" }, "ended"]);
  });
});
