// ==UserScript==
// @name         디스코드에 유튜브 노래 표시 (WinRunner)
// @namespace    local.winrunner.music
// @version      1.0.0
// @description  유튜브에서 듣는 노래의 제목, 채널, 썸네일, 재생 위치를 이 맥의 WinRunner에만 알립니다.
// @match        https://www.youtube.com/*
// @match        https://music.youtube.com/*
// @run-at       document-start
// @noframes
// @grant        GM.xmlHttpRequest
// ==/UserScript==

// 유튜브 말고 다른 페이지에서는 돌지 않고, 보고 있는 주소나 기록은 보내지 않는다.
// scripts/youtube-script.sh가 @KEY@를 이 맥에서만 쓰는 비밀값으로 바꿔 Userscripts 폴더에 넣는다.
// @grant가 있으면 페이지와 나뉜 곳에서 돌기 때문에 유튜브 페이지는 이 값을 읽지 못한다.
(() => {
  "use strict";
  const APP = "http://127.0.0.1:41733/", KEY = "@KEY@";
  const tab = crypto.randomUUID(), isMusicSite = location.hostname === "music.youtube.com";
  const BEAT_MS = 15000; // WinRunner는 40초 동안 소식이 없으면 탭이 닫힌 것으로 본다.
  const SOON_MS = 4000; // 아직 알리지 못했을 때. 광고가 끝난 것은 따로 알려 주는 일이 없다.
  const kinds = new Map();
  let video = null, last = 0, isShown = false, isBusy = false, isStale = false, isReachable = false, retry = 0;

  async function send(message) {
    last = Date.now();
    const answer = GM.xmlHttpRequest({
      method: "POST", url: APP, headers: { "Content-Type": "text/plain" }, timeout: 3000,
      data: JSON.stringify({ key: KEY, tab, ...message }),
    });
    const late = new Promise((done) => setTimeout(done, 5000));
    try { isReachable = (await Promise.race([answer, late]))?.status === 204; } catch { isReachable = false; }
    return isReachable;
  }

  // 영상 종류는 재생 화면 어디에도 안 나와서, 로그인 정보 없이 받은 영상 페이지에서 읽는다. 시청 기록에는 남지 않는다.
  // 일부 공개와 비공개 영상은 친구에게 보이지 않게 숨긴다.
  async function kind(id) {
    if (isMusicSite) return "music";
    if (kinds.has(id)) return kinds.get(id);
    try {
      const page = await (await fetch("/watch?v=" + id, { credentials: "omit" })).text();
      const category = page.match(/"category":"([^"]*)"/)?.[1];
      const isOpen = page.includes('"isUnlisted":false') && page.includes('"isPrivate":false');
      kinds.set(id, !category || !isOpen ? "hidden" : category === "Music" ? "music" : "video");
    } catch { kinds.set(id, "hidden"); }
    if (kinds.get(id) === "hidden") setTimeout(() => kinds.delete(id), 300000); // 잠깐 못 읽었을 수 있다.
    return kinds.get(id);
  }

  // 지금 듣는 것. 안 듣고 있으면 null, 다음 영상으로 바뀌는 중이라 아직 모르면 undefined
  function current() {
    if (!video?.isConnected || video.paused || video.ended || video.muted || video.volume === 0) return null;
    if (video.closest(".ad-showing, .ad-interrupting")) return null;
    const data = navigator.mediaSession?.metadata, art = data?.artwork?.at(-1)?.src ?? "";
    const opened = location.pathname === "/watch" ? new URLSearchParams(location.search).get("v") : null;
    const id = art.match(/\/vi(?:_webp)?\/([\w-]{11})\//)?.[1] ?? (isMusicSite || !data ? opened : null);
    if (!data?.title || (!id && !isMusicSite) || (!isMusicSite && opened && opened !== id)) return undefined;
    return {
      id, title: data.title, artist: data.artist,
      image: id && !art.includes("googleusercontent.com") ? `https://i.ytimg.com/vi/${id}/mqdefault.jpg` : art,
      position: video.currentTime, duration: Number.isFinite(video.duration) ? video.duration : 0, rate: video.playbackRate,
    };
  }

  async function report() {
    if (isBusy) { isStale = true; return; }
    isBusy = true;
    try {
      do {
        isStale = false;
        let song = current();
        if (song === undefined) {
          clearTimeout(retry);
          retry = setTimeout(report, 1000);
          break;
        }
        if (song) {
          // WinRunner가 꺼져 있으면 영상 종류도 알아보지 않는다.
          if (!isShown && !(await send({ playing: false }))) break;
          const type = await kind(song.id);
          song = current(); // 기다리는 동안 바뀌었을 수 있다.
          if (song === undefined) { isStale = true; await new Promise((done) => setTimeout(done, 500)); continue; }
          if (song && type !== "hidden" && (isMusicSite || kinds.get(song.id) === type)) {
            isShown = await send({ playing: true, music: type === "music", ...song });
            continue;
          }
        }
        if (isShown) { isShown = false; await send({ playing: false }); }
      } while (isStale);
    } finally { isBusy = false; }
  }

  // 홈 화면의 미리 보기 영상은 플레이어 밖에 있어 걸러진다.
  function changed(event) {
    const target = event.target;
    if (!(target instanceof HTMLVideoElement) || !target.closest("#movie_player, ytmusic-player")) return;
    video = target;
    if (event.type !== "timeupdate" || Date.now() - last > (isShown || !isReachable ? BEAT_MS : SOON_MS)) report();
  }
  for (const name of ["playing", "pause", "ended", "emptied", "seeked", "ratechange", "volumechange", "durationchange", "timeupdate"]) {
    document.addEventListener(name, changed, true);
  }
  window.addEventListener("pagehide", () => { if (isShown) { isShown = false; send({ playing: false }); } });
})();
