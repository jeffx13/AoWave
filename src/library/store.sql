-- store.db as Store::open creates it; dev/tools/migrate-store.py brings an older store here
-- a change needs a new user_version, and the migration must reach it from the last one
-- no semicolons inside comments: both readers split statements on them

-- extras are counted apart (-1 until a list says), newest is the last main episode as season:number
CREATE TABLE shows (
    link TEXT PRIMARY KEY, title TEXT, cover TEXT, provider TEXT,
    library_type INTEGER, last_watched_index INTEGER, total_episodes INTEGER,
    sort_order INTEGER, show_type INTEGER DEFAULT 0, progress REAL DEFAULT 0,
    place_count INTEGER NOT NULL DEFAULT -1, extras INTEGER NOT NULL DEFAULT -1,
    newest TEXT NOT NULL DEFAULT '');

CREATE TABLE history (
    link TEXT PRIMARY KEY, title TEXT, cover TEXT, provider TEXT,
    last_watched_index INTEGER, total_episodes INTEGER,
    last_played_at INTEGER DEFAULT 0, progress REAL DEFAULT 0,
    episode_title TEXT NOT NULL DEFAULT '', place_count INTEGER NOT NULL DEFAULT -1,
    episode_number REAL, episode_aired INTEGER NOT NULL DEFAULT 0,
    duration REAL NOT NULL DEFAULT 0, still TEXT NOT NULL DEFAULT '',
    show_type INTEGER NOT NULL DEFAULT 0, hidden INTEGER NOT NULL DEFAULT 0);

CREATE TABLE local_progress (
    path TEXT PRIMARY KEY, folder TEXT NOT NULL,
    progress REAL DEFAULT 0, last_played_at INTEGER DEFAULT 0);

-- episode_number is season:number, so a mark finds its episode again after the site reorders
-- progress is in percent, below zero for one that does not count (PlaylistItem::mark)
CREATE TABLE episode_progress (
    show_link TEXT NOT NULL, episode_index INTEGER NOT NULL,
    progress REAL NOT NULL DEFAULT 0, last_played_at INTEGER NOT NULL DEFAULT 0,
    episode_link TEXT NOT NULL DEFAULT '', episode_number TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (show_link, episode_index));

CREATE TABLE sync_state (
    episode_link TEXT NOT NULL, service TEXT NOT NULL, base_pos REAL DEFAULT 0, pushed_pos REAL DEFAULT 0,
    PRIMARY KEY (episode_link, service));

CREATE TABLE sync_outbox (
    episode_link TEXT NOT NULL, service TEXT NOT NULL, seconds REAL, duration REAL,
    queued_at INTEGER, PRIMARY KEY (episode_link, service));

-- one row an entry, begins is the show's episode it starts at, counted through all seasons
-- an empty remote_id says the user unlinked the show, alone that nothing more is linked by itself
CREATE TABLE tracker_links (
    show_link TEXT NOT NULL, service TEXT NOT NULL, remote_id TEXT NOT NULL,
    begins INTEGER NOT NULL DEFAULT 1, title TEXT NOT NULL DEFAULT '',
    status TEXT, score REAL DEFAULT 0, progress INTEGER DEFAULT 0, total INTEGER NOT NULL DEFAULT 0,
    updated_at INTEGER DEFAULT 0, via TEXT NOT NULL DEFAULT '', mal_id TEXT NOT NULL DEFAULT '',
    alone INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (show_link, service, remote_id));

CREATE TABLE downloads (
    base_path TEXT PRIMARY KEY,
    video_name TEXT NOT NULL, folder TEXT NOT NULL,
    link TEXT, display_name TEXT,
    provider TEXT, episode_link TEXT, show_name TEXT,
    episode_number REAL DEFAULT -1, episode_season INTEGER DEFAULT 0, max_height INTEGER NOT NULL DEFAULT 0,
    show_link TEXT, cover TEXT, still TEXT NOT NULL DEFAULT '', episode_index INTEGER NOT NULL DEFAULT -1,
    keep_part INTEGER NOT NULL DEFAULT 0, extra INTEGER NOT NULL DEFAULT 0, progress INTEGER NOT NULL DEFAULT 0);

-- next_at is below zero for a guessed day
CREATE TABLE airing (link TEXT PRIMARY KEY, next_at INTEGER NOT NULL);

-- AUTOINCREMENT keeps ids from coming back, since the bell clears up to the newest id it showed
CREATE TABLE notifications (
    id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, title TEXT, message TEXT,
    link TEXT, provider TEXT, at INTEGER NOT NULL, seen INTEGER NOT NULL DEFAULT 0);

CREATE TABLE finished_downloads (
    path TEXT PRIMARY KEY, title TEXT, finished_at INTEGER NOT NULL, show_link TEXT,
    provider TEXT, show_title TEXT, cover TEXT, still TEXT NOT NULL DEFAULT '', episode_link TEXT,
    episode_index INTEGER NOT NULL DEFAULT -1, episode_number REAL NOT NULL DEFAULT -1,
    season INTEGER NOT NULL DEFAULT 0, extra INTEGER NOT NULL DEFAULT 0);

CREATE TABLE download_groups (folder TEXT PRIMARY KEY, open INTEGER, hidden_at INTEGER NOT NULL DEFAULT 0);

-- the Mangayomi hub's rows as last agreed: its JSON, and AoWave's own fields then (base)
CREATE TABLE mangayomi_rows (
    entity TEXT NOT NULL, client_id INTEGER NOT NULL, show TEXT NOT NULL DEFAULT '',
    key TEXT NOT NULL, json TEXT NOT NULL, base TEXT NOT NULL DEFAULT '',
    updated_at INTEGER NOT NULL DEFAULT 0, pending INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (entity, client_id));

-- one row per day, hour and show
CREATE TABLE watch_time (
    day TEXT NOT NULL, hour INTEGER NOT NULL, show_link TEXT NOT NULL,
    title TEXT NOT NULL DEFAULT '', provider TEXT NOT NULL DEFAULT '', show_type INTEGER NOT NULL DEFAULT 0,
    seconds REAL NOT NULL DEFAULT 0, content_seconds REAL NOT NULL DEFAULT 0,
    skipped_seconds REAL NOT NULL DEFAULT 0, finished INTEGER NOT NULL DEFAULT 0,
    completed INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, hour, show_link));

-- the user's words on a show
CREATE TABLE notes (
    show_link TEXT PRIMARY KEY, title TEXT NOT NULL DEFAULT '', provider TEXT NOT NULL DEFAULT '',
    cover TEXT NOT NULL DEFAULT '', text TEXT NOT NULL, changed_at INTEGER NOT NULL);

-- the player's screenshots of a show, by their file
CREATE TABLE photos (
    file TEXT PRIMARY KEY, show_link TEXT NOT NULL, episode TEXT NOT NULL DEFAULT '',
    at REAL NOT NULL DEFAULT 0, taken_at INTEGER NOT NULL);

-- why is a show's link or a number, page empty while one is on its sheet
CREATE TABLE stickers (
    id INTEGER PRIMARY KEY, kind TEXT NOT NULL, why TEXT NOT NULL DEFAULT '', earned_at INTEGER NOT NULL,
    page TEXT NOT NULL DEFAULT '', x REAL NOT NULL DEFAULT 0, y REAL NOT NULL DEFAULT 0,
    turn REAL NOT NULL DEFAULT 0, UNIQUE (kind, why));

CREATE INDEX idx_photos_show ON photos(show_link);
CREATE INDEX idx_shows_library ON shows(library_type, sort_order);
CREATE INDEX idx_local_progress_folder ON local_progress(folder, last_played_at);
CREATE INDEX idx_history_played ON history(last_played_at);
CREATE INDEX idx_sync_outbox_queued ON sync_outbox(queued_at);
CREATE INDEX idx_finished_show ON finished_downloads(show_link);

PRAGMA user_version = 8;
