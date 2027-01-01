<div align="center">
  <img src="resources/app.ico" alt="" width="96" height="96"/>
  <h1>AoWave</h1>
  <p>Anime and shows from eight sites in one Windows app, played by mpv.</p>
  <p><a href="https://github.com/jeffx13/AoWave/releases/latest"><b>Download</b></a> · Windows 10 or later</p>
  <img src=".github/images/browse-wave.webp" alt="Browse in the Wave theme, with the last show on top and posters below"/>
</div>

- Search 哔哩哔哩, 爱壹帆, OleVod, Duboku, Anikoto, AnimePahe, AllAnime and P-Stream, and go on where you stopped on any of them.
- Danmaku over the video whatever the site, from Bilibili, Tencent, iQIYI, Youku and six more.
- Two subtitles at once for learning a language, with a dictionary a click away.
- Openings and endings skipped, small videos sharpened with Anime4K, ArtCNN or RTX.
- Downloads, a calendar, and a notification when a new episode is out.
- Your place kept in step with AniList, MyAnimeList, Trakt, Kitsu, Simkl and Bangumi, and with Mangayomi on your phone.
- English, 简体中文, 繁體中文, 日本語 and 한국어.

There are four themes, each with a day and a night. Above is Wave.

| Ink | Manga |
|---|---|
| <img src=".github/images/library-ink.webp" alt="The library in the Ink theme at night"/> | <img src=".github/images/browse-manga.webp" alt="Browse in the Manga theme"/> |
| **Scrapbook** | **The player** |
| <img src=".github/images/show-scrapbook.webp" alt="A show's page in the Scrapbook theme"/> | <img src=".github/images/player.webp" alt="The player with its controls"/> |

## Install

Download the zip from [Releases](https://github.com/jeffx13/AoWave/releases/latest), unzip it anywhere and run `AoWave.exe`. The program isn't signed, so Windows may ask first: More info, then Run anyway.

To update, unzip the new version over the old folder. Your library and settings are in `data` and stay.

- AoWave asks GitHub for a newer release when it starts; Settings > General turns that off and has Check now.
- There's no installer. Everything stays in the folder, apart from the "Open with" entries if you turn them on in Settings.
- You need Windows 10 or later (64-bit) and graphics drivers with Direct3D 11.

## More

<details>
<summary><b>Everything it does</b></summary>

- Browse and search several streaming sites, mostly anime and Chinese series, in each site's own orders (latest, popular, top rated and more) with its filters (genre, region, year, season, language, quality…)
- Variety shows listed by issue (第3期下), weekday and full date, their extras counted apart and hidden with one switch
- A show's page with its cast and crew, facts, related shows and the site's counts, and its comments (Bilibili, iyf, OleVod, Anikoto, TMDB reviews), selectable, translated on a click, picked by episode and switched between top and newest at once, which the player's side list shows beside the episodes for the one playing, in an order of its own, a time in one seeking there
- What you watched last at the top of Browse, one click from going on
- Four painted themes, each with a day and a night: Wave (a sea of woodblock waves), Ink (brush and black ink), Manga (a weekly magazine) and Scrapbook, with a few surprises in each
- A library with lists, a watch history by day and statistics on what you watch (time watched, streaks, top shows)
- A notification when a show you follow gets a new episode, plus a calendar of the next ones, their days guessed where the site names none
- Private viewing, which keeps what you play out of the history, your progress, the trackers and Discord
- The mpv player, with picture-in-picture, quick seek previews, A-B loops, a now-playing card and upscaling shaders
- Bilibili and iyf danmaku drawn over the video, and listed in the player's side list and on its panel's Danmaku page to search, jump to, copy or block
- Danmaku for the other sites too, from Bilibili, Tencent Video, iQIYI, Youku, Mango TV, AcFun, Douyin, Sohu, LeTV and Bahamut: found by themselves when name, episode and length fit, else by a search in the player's panel, and mixed from as many of them as you switch on, each with its count (which anime is where comes from [bangumi-data](https://github.com/bangumi-data/bangumi-data), CC BY 4.0)
- The best liked danmaku of each scene first: as many at once as you set or as fit, and none below the likes you ask of each site
- Bilibili's videos too: recommended and popular, with the weekly picks, must-watch, rankings and the music chart as Popular's charts, filtered by plays, length and upload date, with a click from a name to that uploader's latest videos
- Back and forward between the shows you open, and a right-click on any title or name to copy it or search the web
- Two subtitles at once, made for learning a language: the second smaller and in its own colour, both lined up by their timing, any word a click from a dictionary, the second blurred until you pause, and every line listed beside the video to search and jump to
- Subtitles from SubDL and Jimaku, searched by hand or fetched when an episode lacks your second language
- Openings and endings skipped for you (AniSkip)
- Progress synced with AniList, MyAnimeList, Trakt, Kitsu, Simkl and Bangumi
- Lists, watched marks, positions and history shared with Mangayomi through its sync hub
- Episode downloads, several at a time, deleted once watched if you like
- Move a show to another site and keep your progress
- Sites behind Cloudflare load through a hidden browser
- In English, 简体中文, 繁體中文, 日本語 and 한국어, starting in Windows' own language

</details>

<details>
<summary><b>Where things are</b></summary>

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

- Settings > Files and data shows what AoWave keeps and how much room it takes. Each kind can be deleted, whole, by age or one entry at a time, with an Undo, and History, statistics, searches and the choices made for a show can be switched off. It opens the data folder, the mpv folder, mpv.conf and settings.ini too.
- Save a copy, on the same page, puts the library, History and settings into one file, without sign-ins, and Read back takes them from it.
- Mangayomi backup, below it, saves your shows, watched episodes and History as a file that Mangayomi and Tabiyomi open (choose Merge there), and adds what is in one of theirs to your library.
- To back up or move AoWave with everything, copy the whole folder. Watch-list sign-ins and Cloudflare clearances are sealed to your Windows account, so on another PC or account you sign in to them again. To start over, delete `data`.
- Screenshots go to your Pictures folder; `screenshot-directory` in mpv.conf puts them elsewhere.
- Edits to settings.ini are picked up while the app runs.

</details>

<details>
<summary><b>Accounts</b></summary>

All optional. A site's own account is under the site in Settings > Sites, the watch lists, Mangayomi sync and Discord are in Settings > Accounts, and the SubDL and Jimaku keys for subtitles in Settings > Sound and text.

- **Bilibili**: scan the QR code with the Bilibili app. Needed for member-only episodes and progress sync. The card shows the membership and when the session ends.
- **爱壹帆 (iyf)**: Sign in opens iyf's own login page in a window, so the password goes to the site and not to AoWave. Needed for the higher qualities and member videos; the card shows the membership, how many days are left and when it was last checked, and renews a lapsed session by itself. A session that ended but still plays VIP videos keeps showing the membership the last check saw, with its date.
- **AniList**: create a client at [anilist.co/settings/developer](https://anilist.co/settings/developer) with the redirect URL `http://127.0.0.1:43217`, then paste its client ID (the secret is optional).
- **MyAnimeList**: create an app at [myanimelist.net/apiconfig](https://myanimelist.net/apiconfig) with the redirect URL `http://127.0.0.1:43218`, then paste its client ID.
- **Trakt**: create an app at [developer.trakt.tv/apps](https://developer.trakt.tv/apps/new) with the redirect URI `urn:ietf:wg:oauth:2.0:oob`, paste its client ID, then enter the code AoWave shows on the page that opens.
- **Simkl**: create an app at [simkl.com/settings/developer](https://simkl.com/settings/developer/) of the type "TV, devices & command line", paste its client ID, then confirm the code on the page that opens.
- **Kitsu**: your e-mail and password there. The password goes to Kitsu once and is not kept.
- **Bangumi**: create an access token at [next.bgm.tv/demo/access-token](https://next.bgm.tv/demo/access-token) and paste it. It lasts as long as you choose there.
- **Mangayomi sync**: open pairing on a Mangayomi sync hub, paste its `mangayomi-sync://pair` link and allow AoWave on the hub. AoWave then joins as one more device: the lists, watched marks, positions and history of the sites both apps have (爱壹帆, 哔哩哔哩, OleVod, Duboku, Anikoto, AnimePahe, AllAnime, P-Stream, through the matching Mangayomi extensions) travel both ways, the newest change winning. A show removed on one side leaves the other's library and keeps its marks.
- The Bilibili and iyf sessions are plain lines in settings.ini, one for each cookie or token, so you can edit them there. They are picked up while the app runs:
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
- The watch lists' tokens, the Mangayomi sync key and the cookies sites set, Cloudflare clearances included (`provider-cookies.json`), are encrypted with Windows DPAPI, so only your Windows account can read them.

</details>

<details>
<summary><b>Good to know</b></summary>

- Ctrl+K opens the command palette. Every shortcut is listed, and can be changed or removed, behind the keyboard button beside the search in Settings.
- Cloudflare's "checking you're human" page usually clears by itself in the background. If it doesn't within about 15 seconds, a small window shows it. Tick the box if it asks; the window closes by itself once you're through, and the site is left alone for as long as its clearance lasts.
- If a site blocks your network outright, the app tells you. A proxy (Settings > Network and tools) is the way around it, and it covers the sites, downloads and the player.
- If your DNS can't find a site, the app asks 1.1.1.1 and 8.8.8.8 instead.
- What Chinese sites show only in mainland China opens through a relay of your own there (Settings > Network and tools > Chinese sites): `http://relay:<secret>@host:9000`. It is `scripts/china-relay/relay.py`, which refuses requests without the secret. Bilibili always goes through it, the danmaku sites once they turn your address away. It sees your Bilibili sign-in cookies, since signed-in calls need them.
- Accept untrusted certificates (Settings > Network and tools) is on by default: some stream hosts use certificates Windows does not trust. Off, every connection is verified. Anything carrying a sign-in is verified either way.

</details>

<details>
<summary><b>Upscalers</b></summary>

They sharpen a video that is smaller than the screen. Pick one with its key while a video plays, or on the Picture page of the player's panel.

- **Anime4K** (Ctrl+1): the strongest clean-up. It redraws lines thinner and darker, best for anime in low resolution or with poor compression, and only cleans up when the video is not smaller than the screen.
- **RTX Video Super Resolution** (Ctrl+3): milder, for any kind of video on an NVIDIA RTX card; turn it on and set its strength in the NVIDIA App.
- **ArtCNN** (Ctrl+4, and the faster C4F16 with Ctrl+5): the closest to the original drawing.
- Ctrl+0 turns them off. Anime4K and ArtCNN step down to a lighter version by themselves while the graphics card cannot keep up.

</details>

<details>
<summary><b>Building it yourself</b></summary>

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

</details>

<details>
<summary><b>The code</b></summary>

- `src/providers`: the site layer. `provider.h` is the base every site implements, with the optional parts a site hands out (null when it has none): `account()` (sign-in, shown on the settings page), `watchHistory()` (the site's own record of where you are in a video), `danmaku()` (bullet comments over an episode) and `commentSource()` (the comments under a show or an episode, with their replies). Browse asks a site for its `sorts()` and `filterGroups()` and lists a page with `browse()`. `sites/` has a `.h` and a `.cpp` for each site (`allanime`, `anikoto`, `animepahe`, `bilibili`, `duboku`, `iyf`, `olevod`, `pstream`); to add one, subclass `Provider` and list it in `src/app/application.cpp`. `providerlist` is the list of them, and `showdata.h` the show and episode data and `Source`, what a site hands the player.
- `src/media`: `player/` the mpv player item, its tracks, skip times, subtitle search and danmaku (comments to ASS); `playlist/` what plays next, the choice of server, local files and yt-dlp; `render/` how it reaches the screen (`upscaler`, and `videooutput` for the Direct3D composition and the shader cache).
- `src/library`: the library, history and SQLite store; `mangayomisync` AoWave as a Mangayomi sync device; `downloads/` the download queue; `trackers/` the watch-list trackers, one `.cpp` per site.
- `src/net`: HTTP, cookies, the Cloudflare check and hidden browser, the HLS proxy.
- `src/ui`: the QML (`main.qml`, the `Ui` and `Theme` singletons, `Components/`, `Pages/`, `Player/`, `Themes/` with what each theme draws its own way, `shaders/`), the models behind it (`CurrentShow`, search results, shortcuts), `stage`, which paints the moving pictures, and `inker`, which draws a picture's outlines and finds the face in it. The themes' pictures are in `resources/themes`.
- `src/app`: `Application`, `MainWindow` (pages, notifications), settings, the log and the small shared headers; `launcher.cpp` is the small AoWave.exe that starts the app from `app`, `main.cpp` the entry point of the app itself (`AoWaveCore.dll`), and `app.manifest` and `app.rc.in` go into the exe.
- `src/system`: Windows specifics: encryption, taskbar, media keys, notifications, crash reports, Discord, the single-instance guard.

</details>

AoWave doesn't host anything. It reads sites anyone can open in a browser, and what you watch is up to you.
