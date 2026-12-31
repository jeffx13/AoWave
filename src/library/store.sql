-- store.db as Store::open creates it
-- a change needs a new user_version: Store::update carries an older store over by column name
-- a statement ends at a semicolon before a line end, and comments hold none
-- a text left out or given as NULL is kept as '', so no query asks for both

-- every show anything is kept about, each fact once: a list is Library::LibraryType, -1 for none
-- last_played_at is 0 when never played, hidden takes a played one out of History
-- place is the episode Continue stands at, by its link, place_count the main ones up to it
-- extras are counted apart (-1 until a list says), newest is the last main episode
-- next_at is below zero for a guessed day, changed_at (ms) the last change of the list
CREATE TABLE shows (
    link TEXT PRIMARY KEY, provider TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', title TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    cover TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', show_type INTEGER NOT NULL DEFAULT 0,
    library_type INTEGER NOT NULL DEFAULT -1, sort_order INTEGER NOT NULL DEFAULT 0,
    last_played_at INTEGER NOT NULL DEFAULT 0, hidden INTEGER NOT NULL DEFAULT 0,
    place TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', place_count INTEGER NOT NULL DEFAULT -1,
    total_episodes INTEGER NOT NULL DEFAULT 0, extras INTEGER NOT NULL DEFAULT -1,
    newest_season INTEGER NOT NULL DEFAULT 0, newest_number REAL NOT NULL DEFAULT -1,
    next_at INTEGER NOT NULL DEFAULT 0,
    changed_at INTEGER NOT NULL DEFAULT (CAST(unixepoch('subsec') * 1000 AS INTEGER)));

-- an episode played, marked or stamped, by its link, or row:N until a list names the one there
-- row is where its list had it last, -1 once gone, number -1 without one, titled when its name is the label
-- position and duration are ms, a duration below zero is unknown and position a share of it
-- uncounted is 1 for one unmarked before the place, 2 for one a jump passed over (PlaylistItem::mark)
CREATE TABLE episodes (
    show_link TEXT NOT NULL, link TEXT NOT NULL, row INTEGER NOT NULL DEFAULT -1,
    season INTEGER NOT NULL DEFAULT 0, number REAL NOT NULL DEFAULT -1,
    title TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', titled INTEGER NOT NULL DEFAULT 0,
    aired_at INTEGER NOT NULL DEFAULT 0, still TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    watched INTEGER NOT NULL DEFAULT 0, position INTEGER NOT NULL DEFAULT 0,
    duration INTEGER NOT NULL DEFAULT 0, uncounted INTEGER NOT NULL DEFAULT 0,
    last_played_at INTEGER NOT NULL DEFAULT 0,
    changed_at INTEGER NOT NULL DEFAULT (CAST(unixepoch('subsec') * 1000 AS INTEGER)),
    PRIMARY KEY (show_link, link));

-- a file's own progress, whichever show it counts for; Windows' paths are one however they are spelled
CREATE TABLE files (
    path TEXT COLLATE NOCASE PRIMARY KEY, folder TEXT NOT NULL COLLATE NOCASE,
    watched INTEGER NOT NULL DEFAULT 0, position INTEGER NOT NULL DEFAULT 0,
    duration INTEGER NOT NULL DEFAULT 0, uncounted INTEGER NOT NULL DEFAULT 0,
    last_played_at INTEGER NOT NULL DEFAULT 0);

-- what was picked for one show, by the names in Choice, changed_at in ms as everywhere
CREATE TABLE choices (
    show_link TEXT NOT NULL, name TEXT NOT NULL, value TEXT NOT NULL, changed_at INTEGER NOT NULL,
    PRIMARY KEY (show_link, name));

CREATE TABLE sync_state (
    episode_link TEXT NOT NULL, service TEXT NOT NULL, base_pos REAL NOT NULL DEFAULT 0, pushed_pos REAL NOT NULL DEFAULT 0,
    PRIMARY KEY (episode_link, service));

CREATE TABLE sync_outbox (
    episode_link TEXT NOT NULL, service TEXT NOT NULL, seconds REAL NOT NULL, duration REAL NOT NULL,
    queued_at INTEGER NOT NULL, PRIMARY KEY (episode_link, service));

-- one row an entry, begins is the show's episode it starts at, counted through all seasons
-- an empty remote_id says the user unlinked the show, alone that nothing more is linked by itself
CREATE TABLE tracker_links (
    show_link TEXT NOT NULL, service TEXT NOT NULL, remote_id TEXT NOT NULL,
    begins INTEGER NOT NULL DEFAULT 1, title TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    status TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', score REAL NOT NULL DEFAULT 0,
    progress INTEGER NOT NULL DEFAULT 0, total INTEGER NOT NULL DEFAULT 0,
    updated_at INTEGER NOT NULL DEFAULT 0, via TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', mal_id TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    alone INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (show_link, service, remote_id));

CREATE TABLE downloads (
    base_path TEXT PRIMARY KEY,
    video_name TEXT NOT NULL, folder TEXT NOT NULL,
    link TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', display_name TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    provider TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', episode_link TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    show_name TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    season INTEGER NOT NULL DEFAULT 0, number REAL NOT NULL DEFAULT -1, max_height INTEGER NOT NULL DEFAULT 0,
    show_link TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', cover TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    still TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', row INTEGER NOT NULL DEFAULT -1,
    keep_part INTEGER NOT NULL DEFAULT 0, extra INTEGER NOT NULL DEFAULT 0, progress INTEGER NOT NULL DEFAULT 0);

-- AUTOINCREMENT keeps ids from coming back, since the bell clears up to the newest id it showed
CREATE TABLE notifications (
    id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, title TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    message TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', link TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    provider TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', at INTEGER NOT NULL, seen INTEGER NOT NULL DEFAULT 0);

CREATE TABLE finished_downloads (
    path TEXT PRIMARY KEY, title TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', finished_at INTEGER NOT NULL,
    show_link TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', provider TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    show_title TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', cover TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    still TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', episode_link TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    row INTEGER NOT NULL DEFAULT -1, season INTEGER NOT NULL DEFAULT 0, number REAL NOT NULL DEFAULT -1,
    extra INTEGER NOT NULL DEFAULT 0);

CREATE TABLE download_groups (folder TEXT PRIMARY KEY, open INTEGER, hidden_at INTEGER NOT NULL DEFAULT 0);

-- the Mangayomi hub's rows as last agreed: its JSON, and AoWave's own fields then (base)
CREATE TABLE mangayomi_rows (
    entity TEXT NOT NULL, client_id INTEGER NOT NULL, show TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    key TEXT NOT NULL, json TEXT NOT NULL, base TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    updated_at INTEGER NOT NULL DEFAULT 0, pending INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (entity, client_id));

-- one row per day, hour and show
CREATE TABLE watch_time (
    day TEXT NOT NULL, hour INTEGER NOT NULL, show_link TEXT NOT NULL,
    seconds REAL NOT NULL DEFAULT 0, content_seconds REAL NOT NULL DEFAULT 0,
    skipped_seconds REAL NOT NULL DEFAULT 0, finished INTEGER NOT NULL DEFAULT 0,
    completed INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, hour, show_link));

-- the user's words on a show
CREATE TABLE notes (
    show_link TEXT PRIMARY KEY, text TEXT NOT NULL, changed_at INTEGER NOT NULL);

-- the player's screenshots of a show, by their file
CREATE TABLE photos (
    file TEXT PRIMARY KEY, show_link TEXT NOT NULL, episode TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
    at REAL NOT NULL DEFAULT 0, taken_at INTEGER NOT NULL);

-- why is a show's link or a number, page empty while one is on its sheet
CREATE TABLE stickers (
    id INTEGER PRIMARY KEY, kind TEXT NOT NULL, why TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', earned_at INTEGER NOT NULL,
    page TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '', x REAL NOT NULL DEFAULT 0, y REAL NOT NULL DEFAULT 0,
    turn REAL NOT NULL DEFAULT 0, UNIQUE (kind, why));

CREATE INDEX idx_photos_show ON photos(show_link);
CREATE INDEX idx_shows_library ON shows(library_type, sort_order);
CREATE INDEX idx_shows_played ON shows(last_played_at);
CREATE INDEX idx_files_folder ON files(folder, last_played_at);
CREATE INDEX idx_sync_outbox_queued ON sync_outbox(queued_at);
CREATE INDEX idx_finished_show ON finished_downloads(show_link);

-- a write that sets no change time gets now, so a sync knows which of two changes came later
CREATE TRIGGER shows_changed AFTER UPDATE OF library_type ON shows
    WHEN NEW.library_type <> OLD.library_type AND NEW.changed_at = OLD.changed_at
    BEGIN UPDATE shows SET changed_at = CAST(unixepoch('subsec') * 1000 AS INTEGER) WHERE link = NEW.link; END;
CREATE TRIGGER episodes_changed AFTER UPDATE OF watched, position ON episodes
    WHEN (NEW.watched <> OLD.watched OR NEW.position <> OLD.position) AND NEW.changed_at = OLD.changed_at
    BEGIN UPDATE episodes SET changed_at = CAST(unixepoch('subsec') * 1000 AS INTEGER)
    WHERE show_link = NEW.show_link AND link = NEW.link; END;

PRAGMA user_version = 9;
