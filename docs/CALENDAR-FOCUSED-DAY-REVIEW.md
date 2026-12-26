# Work Tools · a selected day in a capped month (#31)

The month grid, Sunday-first Cairo civil-date layout, week/month stepper, local selected-day filter, VoiceOver full-date labels, accessibility-size menu and baseline month tests already exist at 55cc5864. The old roadmap row calling for an entirely new month grid is stale.

The actual generated list accepts `from`, `to`, one `status` and a maximum `limit` of 100 without pagination. The existing capped month showed only local matches; a busy early month could make a later date appear empty when the server offered those records on a narrower authorized read. The fix keeps complete-month selection entirely local and reads the exact selected Cairo civil day's range only when the month reached the cap. Calendar scope, selected status and the generated list operation are unchanged.

- The month grid still represents only loaded month records, with localized question marks for unknown counts rather than a false empty day. The separately checked agenda does not overwrite the month's counts.
- A day still at the cap is explicitly incomplete; ordinary empty-state text is reserved for a complete answer. A refused/unavailable response does not become an empty day, and retry reads the exact day again.
- Changing the date, period or status retires the old separate result; a late reply cannot populate another date. A fresh day read is deduplicated, and a parent refresh checks that day again if needed. Same-scope denial removes old month/day items and grants. Pending or failed reads cannot offer stale write controls. The event detail also distinguishes a pending/failed focused read from a missing event.
- The DEBUG-only fixture has one hundred events on the first date and one on the last, making the cap reproducible without creating any live or sample records in a backend. Five new model tests cover recovery, a still-capped day, date/status changes, deduplication, retry and denied scope. Existing month tests remain unmodified.
- Five new EN/AR entries, including the localized uncertainty marker. Existing native layout, Dynamic Type, date labels and RTL are retained. Native execution and screenshot proof remain held.

No additional server API, permission, cross-calendar sync or write is introduced. Linking a calendar event directly to a candidate still needs its own confirmed generated action contract; the existing Hiring scheduling flow remains separate.
