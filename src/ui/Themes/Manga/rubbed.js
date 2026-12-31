.pragma library
// rubbed spots per show as [x, y] shares of the panel
var shows = {}
function of(link) { return shows[link] ?? (shows[link] = { at: [], seen: {}, whole: false }) }
