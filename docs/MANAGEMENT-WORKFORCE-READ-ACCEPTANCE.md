# Management workforce read slice

This is an independent native, read-only Management Space slice. It does not
activate a live route or infer access from a role. The coordinator must first
accept current, typed Management authority, and retire this model on every
space, session or authority change. A linked or limited Employee/Work Space
never receives this Management model.

## Implementation and evidence

- Native Management Dashboard shows only a matched workspace/account identity,
  explicitly unavailable aggregate figures, separately admitted own My Day
  tasks, and actual callbacks to granted Requests or People routes.
- Requests uses individually admitted kinds, an exact request subject grant, an
  independent state for each kind, local received-list search/status/type filter,
  and read-only request detail. It never turns a restricted kind into a zero,
  counts a partial result as the queue total, or presents Approve/Decline.
- People uses independent directory and detail grants anchored to both employee
  and person identifiers. Search/status/reveal-more describe received rows
  only. A directory row cannot grant detail access. Work-detail projection
  deliberately omits contact, identity documents, salary, bank and edit data.
- All reads validate the current session before and after a transport await.
  Every lane has an independent request nonce and clears data, search/filter,
  detail selection and request state before access can be replaced. Results
  from retired epochs cannot update a fresh model.
- The private live gates remain open in #4/#56: the pinned generated contract
  does not establish the complete, authoritative Management data/subject and
  source truth required to read these surfaces. No URL, legacy endpoint,
  broader company query, inferred count, or live credential is used. The
  default ManagementReadAPI explicitly returns unavailable. Generated schema
  projections are tested with disposable responses only; they do not establish
  real authorization, completeness, or hosted functionality.
- DEBUG ManagementReviewFixture only accepts explicitly supplied, distinct
  synthetic account identities and record namespaces. Workforce and restricted
  samples are tagged through independent access grants; no transport, write,
  model/provider call or real data is used. These fixture accounts must be
  composed via the existing reviewed DEBUG fixture path, never live launch.

## Acceptance

The feature tests exercise generated response decoding and received coverage,
foreign/duplicate record rejection, strict own-task identity, no IO on denied
or unknown authority, per-kind request failure, separately admitted People
detail, local filter/pagination, and delayed result rejection after retirement.
The named ManagementJourney catalog provides explicit English/Arabic UI copy;
a native app build must compile and check both localized resource tables.

In the combined native review, verify management-first landing for an actually
granted synthetic hybrid, native search and filters, read-only request detail,
People detail only on the admitted record, and removal of Requests/People in
the restricted Management account. A space/account switch must dismiss an old
detail and remove old row labels before new data appears. EN/AR, compact and
larger text, dark/light, keyboard/search and native sheet Back/Close behavior
remain required. The public-safe simulator fixture is not a live or physical
device test. Private staging must verify exact current grants, subjects and
failure contracts independently before enabling any hosted read.
