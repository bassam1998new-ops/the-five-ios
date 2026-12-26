# Session-to-space audit (26 December 2026)

Scope: iOS draft #69 at `677fdbe6`; no account, service, data, or permission was changed. These are code-level findings, not signed-in staging proof.

## One bounded correction

GET /v1/session returns the current caller's actor. The web and iOS use the authority record within it. The web validator rejects absent, null, negative, fractional, nonnumeric and out-of-JavaScript-safe-integer-range membership generations. At this head iOS ignored the field. The iOS projection now rejects those records before considering any local space. Zero and valid positive generations remain valid. A bad actor, wrong organization or malformed employee ID is still refused. Valid generation on its own grants nothing. This is validation, not generation replay protection or a policy change.

Canonical web source: `lib/team-access/authority.ts` (blob `43346c515321798774ee6785dc849330e04cbab5`, identical on main `4185e4c2` and staging `b6917586`). On that staging snapshot, `services/api/src/app.ts` returns the resolved actor, `services/api/src/actor.ts` calls the bearer-authenticated `mobile_resolve_actor_v1`, and the SQL function reads `team_access_actor_authority_v1`. No new route is required for this validation. Neither the opaque OpenAPI authority dictionary nor a page link is proof of new access.

Verification: on synthetic inputs, the isolated canonical web parser agreed with 12 cases: seven malformed/missing generations refused; zero, one and the largest safe integer accepted; mismatched actor and organization refused. The authored Swift regression tests feed matching wire JSON through the generated decoder, including linked and unlinked controls. Run them on the supported Swift toolchain with `swift test --package-path Packages/CoreNetwork --filter MembershipGenerationTests`. The local source lane had no Swift compiler; native tests were **not run here**.

## Historical acceptance cases: exact login destination

The source-level admission gap below now has a generated projection in the same
session contract. Backend #2838 is merged at staging commit
`0cd78349771ddc4ea857c1273d4da1b4113d4e66`; see [the consumer and contract provenance](SESSION-HR-SPACES.md).
The original membership guard and the acceptance cases are retained. Compiler,
native and served staging verification remain held; these are not release proof.

The private canonical inputs are current; do not infer management or partial employee admission solely from another section, an account title, a menu item or a successful read. The following are acceptance cases, **not passing iOS proof**:

| Fresh signed-in actor | Expected result |
| --- | --- |
| Eligible staff with dashboard access but only Home-visible work | Management first; no extra sections |
| Eligible staff without an employee link | Limited Work Space (Home/Me); no personal data |
| Pure employee with a current same-organization employee link | Employee only; no Management switch |
| Unlinked non-staff employee | No staff Work Space; preserve the web's appropriate public/denied landing |
| Denied Home, missing/invalid authority or lost grant | No fallback into an unauthorized space; no previous actor's data |

Canonical evidence: `app/(app)/home/page.tsx` (blob `81d8d47ffe`) distinguishes the employee Home from management after `homeEntryFor`. `lib/employee/portal-switch.ts` (blob `e4308dab73`) restricts unlinked switching to eligible staff. Executing its existing predicate with synthetic unlinked inputs admitted HR/manager and rejected employee/member/unknown. At the audited #69 baseline, the iOS projection discarded role and other web inputs; its space builder admitted any projected session to the Employee shell, and used Home plus another team/all section for Management. The same projected sections, reaches and null employee link cannot encode both expected staff and non-staff outcomes.

The original correction called for establishing the exact Home/eligible-unlinked decisions from the same server policy, for the current actor, organization and membership; prefer existing generated session fields if proven sufficient. Adding server-resolved decisions to that **existing** contract required separate approval; this was subsequently approved and implemented in #2838. Keep linked personal data and each operation independently guarded. Record four synthetic signed-in persona journeys plus revoked/foreign-organization isolation; the test fixture is not a substitute. No new grant, client role table, live access, shadow endpoint or production policy is included in the correction.
