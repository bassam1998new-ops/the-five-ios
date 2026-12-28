# Recorded application stage history

The 212-operation contract provides the read-only GET on one active application.
The exact source route returns application/candidate/role IDs, recorded from
(nullable), to and recorded time, and the bounded consumed offset. It checks caller
authority, active parent and current candidate again before returning. No new
stage move, email, offer, salary, private notes, actor identity or mutation exists.

The native candidate detail already carries raw required updatedAt strings for
both its candidate and applications. The adapter now retains those exact strings
as validated stamps, not re-encoded dates. Before and after every event page,
the selected active application, candidate, role, original revision strings,
stage and timestamps must match the freshly returned candidate. The local page
lease and current scope/revision are checked at credential preparation, wire
dispatch/replay and publication. It drops data on selection change, retirement,
disappearance, superseding page, failure or inconsistent page. This is a
fresh-read fence, not an atomic CAS or new authority. The backend remains the
actual caller-RLS permission boundary.

Missing nullable keys differ from explicit null. The narrow transport checks
exact response keys and a bounded body; the typed adapter checks IDs, valid
fractional/whole-second instants, nonempty stages, duplicates, newest-first
ordering, echoed offset/limit and exact consumed next offset. Unknown recorded
stages are literal read-only values, never new move targets. Empty success and
unavailable are separate. An inconsistent or shrinking subsequent page withholds
the entire history and requires reopening/refreshing through the current record.
History is not reconstructed from current stage.

## Evidence plan (authored source, native not run)
- Wire fixtures: separate actual preview seed rows, page size one and consumed
  offset, genuine empty, unavailable archived, denied actor, unknown stage,
  fractional timestamp and explicit null; malformed/foreign parent, missing keys,
  duplicates, ordering and page bounds fail closed, no writes.
- Page tests: same-application pages, replacement and pause, exact lexical
  candidate/application stamp change while IDs and instant match, held response
  across selection change, route retirement and zero old-page dispatch.
- EN and AR: existing Candidate route opens Stage history for the same active
  application, reads first then more, shows explicitly recorded/unknown previous
  and next stage, Cairo time and read-only notice; true empty vs unavailable,
  Arabic RTL and larger text stay readable. Integrate new capture names only in
  one agreed native gate, retain existing screenshots and business assertions.
- Private staged fake-company read proof is separate: exact deployed 212,
  caller/subject scope, visible event IDs and denied foreign/archived records,
  no stage changes or messages. No provider/production/signed distribution.
