# yt-dlp EJS challenge solver (vendored)

`yt.solver.core.min.js` and `yt.solver.lib.min.js` are the unmodified release assets of
[yt-dlp/ejs 0.9.0](https://github.com/yt-dlp/ejs/releases/tag/0.9.0) (2026-12-05, tag commit
`5af8de3`). `Challenge.swift` runs them in JavaScriptCore to solve the `n` and `sig` challenges
on the YouTube Music web player's stream URLs (the Premium path).

| File | SHA-256 |
|---|---|
| `yt.solver.core.min.js` | `0d53402acfb7633a0cef0f7721a4c6afcaf535e69b9929b3735cd91d86b4d304` |
| `yt.solver.lib.min.js` | `e6fe4b2737342acc9d89fa5f92d396327f70e4eb440502559dd10698db4eeb92` |

**Licenses:** ejs is released under the [Unlicense](https://github.com/yt-dlp/ejs/blob/main/LICENSE)
(public domain). `yt.solver.lib.min.js` bundles meriyah 7.4.2 (ISC) and astring 1.9.0 (MIT); their
license notices are kept in that file's header comment.

**Updating:** when YouTube ships a player the solver can't read, download both `.min.js` assets
from the newest ejs release, replace them here, update this table, and run
`NEIRO_LIVE=1 swift test` (the live solver test fetches the current player and solves a real URL).
