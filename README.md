<div align="center">
  <img src="resources/app.ico" alt="" width="96" height="96"/>

  <h1>AoWave</h1>

  <p><strong>Watch anime and shows from several sites in one Windows app, with mpv as the player.</strong></p>

  <p>
    <img src="https://img.shields.io/badge/platform-Windows%2010%2B-0078D6?style=flat-square" alt="Platform: Windows 10+"/>
    <img src="https://img.shields.io/badge/Qt-6.12-41CD52?style=flat-square" alt="Qt 6.12"/>
    <img src="https://img.shields.io/badge/C%2B%2B-20-00599C?style=flat-square" alt="C++20"/>
  </p>
</div>

## Features

- Browse and search several streaming sites, mostly anime and Chinese series, in each site's own orders (latest, popular, top rated and more) with its filters (genre, region, year, season, language, quality…)
- Variety shows listed by issue and air date, their extras marked and played in order, so a show is done only when they are
- A show's page with its cast and crew, facts, related shows and the site's counts, and its comments (Bilibili, iyf, OleVod, Anikoto, TMDB reviews), selectable, picked by episode and switched between top and newest at once, which the player's sidebar shows beside the episode list for the episode playing, in an order of its own, a time in one seeking there
- A library with lists, a watch history by day and stats on what you watch (time watched, streaks, top shows)
- A notification when a show you follow gets a new episode, plus an airing calendar
- The mpv player, with picture-in-picture, quick seek previews, A-B loops, a now-playing card and upscaling shaders
- Bilibili and iyf danmaku drawn over the video, and listed in the player's sidebar and on its panel's Danmaku page to search, jump to, copy or block
- Bilibili's videos too: recommended and popular, with the weekly picks, must-watch, rankings and the music chart as Popular's charts, filtered by plays, length and upload date, with a click from a name to that uploader's latest videos
- Back and forward between the shows you open, and a right-click on any title or name to copy it or search the web
- Subtitle search through SubDL
- Openings and endings skipped for you (AniSkip)
- Progress synced with AniList, MyAnimeList and Trakt
- Lists, watched marks, positions and history shared with Mangayomi through its sync hub
- Episode downloads, several at a time
- Move a show to another site and keep your progress
- Sites behind Cloudflare load through a hidden browser
- In English, 简体中文, 繁體中文, 日本語 and 한국어, starting in Windows' own language

## Install

There is no release to download yet, so build it first (see [Building](#building)). `scripts\package.ps1` then makes a zip in `dist\`: unzip it anywhere and run `AoWave.exe`.

- AoWave asks GitHub for a newer release when it starts; Settings > System > About turns that off and has Check now.
- There's no installer. Everything stays in the folder, apart from the "Open with" entries if you turn them on in Settings.
- You need Windows 10 or later (64-bit) and graphics drivers with Direct3D 11.

## Where things are

```
AoWave\
  AoWave.exe
  app\          the program; leave it as it is
  data\         made on first run
    settings.ini
    store.db              library, history, downloads
    provider-cookies.json site cookies and Cloudflare clearances, encrypted
    mpv\                  mpv.conf, input.conf, shaders
    logs\                 AoWave.log and crash reports
    browser\              the hidden browser's profile
    cache\                posters, subtitles, danmaku, Qt's and other caches; safe to delete
```

- Settings > System > Storage has buttons for the data folder, the mpv folder, mpv.conf and settings.ini, and clears the cached covers, danmaku and subtitles.
- To back up or move AoWave, copy the whole folder. Watch-list sign-ins and Cloudflare clearances are sealed to your Windows account, so on another PC or account you sign in to AniList, MyAnimeList and Trakt again. To start over, delete `data`.
- Edits to settings.ini are picked up while the app runs.

## Accounts

All optional, in Settings > Accounts: Sites holds the sites' own accounts and the SubDL key for subtitle search, Trackers and sync the watch lists, Mangayomi sync and Discord.

- **Bilibili**: scan the QR code with the Bilibili app, or paste the cookies from a browser. Needed for member-only episodes and progress sync. The card shows the membership and when the session ends.
- **爱壹帆 (iyf)**: Sign in opens iyf's own login page in a window, so the password goes to the site and not to AoWave. Needed for the higher qualities and member videos; the card shows the membership, how many days are left and when it was last checked, and renews a lapsed session by itself. A session that ended but still plays VIP videos keeps showing the membership the last check saw, with its date.
- **AniList**: create a client at [anilist.co/settings/developer](https://anilist.co/settings/developer) with the redirect URL `http://127.0.0.1:43217`, then paste its client ID (the secret is optional).
- **MyAnimeList**: create an app at [myanimelist.net/apiconfig](https://myanimelist.net/apiconfig) with the redirect URL `http://127.0.0.1:43218`, then paste its client ID.
- **Trakt**: paste the client ID and secret, then enter the code it shows at trakt.tv.
- **Mangayomi sync**: open pairing on a Mangayomi sync hub, paste its `mangayomi-sync://pair` link and allow AoWave on the hub. AoWave then joins as one more device: the lists, watched marks, positions and history of the sites both apps have (爱壹帆, 哔哩哔哩, OleVod, Duboku, Anikoto, AnimePahe, AllAnime, P-Stream, through the matching Mangayomi extensions) travel both ways, the newest change winning. A show removed on one side leaves the other's library and keeps its marks.
- The Bilibili and iyf sessions are plain lines in settings.ini, one for each cookie or token, so you can paste or edit them there (or paste into the card, in any shape: a cookie header, `a=b; c=d`, or the JSON a site keeps). They are picked up while the app runs:
  ```
  [bilibili]
  cookies\SESSDATA=...
  cookies\bili_jct=...
  cookies\DedeUserID=...
  [iyf]
  auth\uid=...
  auth\sign=...
  auth\token=...
  ```
- AniList, MyAnimeList and Trakt tokens, the Mangayomi sync key and the cookies sites set, Cloudflare clearances included (`provider-cookies.json`), are encrypted with Windows DPAPI, so only your Windows account can read them.

## Good to know

- Ctrl+K opens the command palette. Every shortcut is listed, and can be changed or removed, in Settings > Keyboard shortcuts, where the sidebar jumps to each group (Player, Explore, Everywhere).
- Cloudflare's "checking you're human" page usually clears by itself in the background. If it doesn't within about 15 seconds, a small window shows it. Tick the box if it asks; the window closes by itself once you're through, and the site is left alone for as long as its clearance lasts.
- If a site blocks your network outright, the app tells you. A proxy (Settings > System > Network) is the way around it, and it covers the sites, downloads and the player.
- If your DNS can't find a site, the app asks 1.1.1.1 and 8.8.8.8 instead.
- `bilibili/proxy` in settings.ini points at a mainland relay for region-locked Bilibili shows: `http://relay:<secret>@host:9000`. See `scripts/bilibili-relay/relay.py`, which refuses requests without the secret. The relay sees your Bilibili sign-in cookies, since signed-in calls need them.
- Settings > System > Network > Accept untrusted certificates is on by default: some stream hosts use certificates Windows does not trust. Off, every connection is verified. Anything carrying a sign-in is verified either way.

## AnimeJaNai

AI upscaling with [AnimeJaNai](https://github.com/the-database/mpv-AnimeJaNai), for an NVIDIA RTX card (DirectML on others).

1. Unpack an AnimeJaNai 3.7.x package anywhere (3.6.x works, without frame interpolation), then pick its folder in Settings > System > Tools > AnimeJaNai. The libmpv that `scripts\download-tools.ps1` fetches is the build with its filter.
2. Pick AnimeJaNai with Ctrl+2, or in the player's Picture tab, which Settings > Player > Picture adjustments turns on. The first time, the filter builds its TensorRT engines (about a minute, in the background); the video plays as it is until they are ready.
3. It steps down to a lighter model by itself when frames drop, and plays a video as it is when this PC cannot keep up, at faster speeds too.
4. Frame interpolation in the Picture tab (off by default) doubles 24 to 30 fps video with RIFE where the graphics card has the time for it (small pictures, 480p to PAL at 24 or 25 fps on an RTX 5080 Laptop), from the `animejanai\rife` models of the 3.7.x package. The player says so when it skips a video.

The chains it uses are worked out from what a frame costs on this PC, not read from a table (`src/media/render/animejanai.cpp`).

## Building

You need Visual Studio 18 with C++, Qt 6.12 for MSVC 64-bit (with Qt WebEngine and Qt Shader Tools), [vcpkg](https://github.com/microsoft/vcpkg) with `VCPKG_ROOT` set, CMake 3.22+ and Ninja. `scripts\build.cmd` calls Visual Studio 18 Community's `vcvars64.bat` and finds Qt in `C:\Qt\6.12.0\msvc2022_64`; for another edition or folder, set `VCVARS` or `QT_DIR` to its path.

```
powershell -ExecutionPolicy Bypass -File scripts\download-tools.ps1
                              yt-dlp, ffmpeg, N_m3u8DL-RE, libmpv and the upscaling shaders, pinned and hash-checked
scripts\build.cmd release     in build\release; with no preset, debug in Qt Creator's Debug folder
scripts\package.ps1           a release zip in dist\
```

- vcpkg installs libxml2, zlib and the QR code library the first time you configure.
- `scripts\build.cmd debug --target app_module_qmllint` lints the QML; any warning fails it.
- `cmake --install <Release build folder>` puts a runnable copy in `deploy` inside it.
- `-DAOWAVE_ANIMEJANAI=OFF` leaves AnimeJaNai out: no backend (`animejanai.h/.cpp`), no settings row, no Picture tab entry. The `noaji` preset (`scripts\build.cmd noaji`) builds that in `build\noaji`.

## Code

- `src/providers`: the site layer. `provider.h` is the base every site implements, with the optional parts a site hands out (null when it has none): `account()` (sign-in, shown on the settings page), `watchHistory()` (the site's own record of where you are in a video), `danmaku()` (bullet comments over an episode) and `commentSource()` (the comments under a show or an episode, with their replies). Explore asks a site for its `sorts()` and `filterGroups()` and lists a page with `browse()`. `sites/` has a `.h` and a `.cpp` for each site (`allanime`, `anikoto`, `animepahe`, `bilibili`, `duboku`, `iyf`, `olevod`, `pstream`); to add one, subclass `Provider` and list it in `src/app/application.cpp`. `providerlist` is the list of them, and `showdata.h` the show and episode data and `Source`, what a site hands the player.
- `src/media`: `player/` the mpv player item, its tracks, skip times, subtitle search and danmaku (comments to ASS); `playlist/` what plays next, the choice of server, local files and yt-dlp; `render/` how it reaches the screen (`upscaler`, `animejanai`, and `videooutput` for the Direct3D composition and the shader cache).
- `src/library`: the library, history and SQLite store; `mangayomisync` AoWave as a Mangayomi sync device; `downloads/` the download queue; `trackers/` the watch-list trackers (AniList, MyAnimeList, Trakt).
- `src/net`: HTTP, cookies, the Cloudflare check and hidden browser, the HLS proxy.
- `src/ui`: the QML (`main.qml`, the `Ui` and `Theme` singletons, `Components/`, `Pages/`, `Player/`, `shaders/`) and the models behind it (`CurrentShow`, search results, shortcuts).
- `src/app`: `Application`, `MainWindow` (pages, notifications), settings, the log and the small shared headers; `launcher.cpp` is the small AoWave.exe that starts the app from `app`, `main.cpp` the entry point of the app itself (`AoWaveCore.dll`), and `app.manifest` and `app.rc.in` go into the exe.
- `src/system`: Windows specifics: encryption, taskbar, media keys, notifications, crash reports, Discord, the single-instance guard.

## Disclaimer

AoWave doesn't host anything. It reads sites anyone can open in a browser, and what you watch is up to you.
