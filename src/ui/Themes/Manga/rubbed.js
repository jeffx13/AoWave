.pragma library
// rubbed spots as [x, y] shares of the panel, per show, kept until the app closes
var shows = {}
function of(link) { return shows[link] ?? (shows[link] = { at: [], seen: {}, whole: false }) }
