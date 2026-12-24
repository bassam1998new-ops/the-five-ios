# HR spaces: routing foundation (review only)

This foundation represents two presentation spaces within the HR product. It is not a new
product, identity, role, permission, feature implementation, or live authority adapter.
The current shell and existing synthetic employee journey are unchanged.

## Landing and selection

- A verified Management dashboard grant and implemented Management Home destination are
  required for Management eligibility. An employee link or any other management permission
  does not establish dashboard access. Management Home is not the separate organization overview.
- When both spaces are positively eligible, the first landing is Management. Employee-only
  lands directly in Employee Space; Management-only has no switch to Employee. If neither
  space is eligible, nothing opens. Missing, unknown, denied, malformed, expired and stale
  authority cannot authorize routes.
- The employee's own space has distinct Home, Attendance, Payslips, Leave, Documents and Me
  destinations, plus the personal check-in flow. Verified own-employment identity is required
  for personal attendance, pay, leave, documents and check-in. A person identifier is not an
  employee identifier, and personal results must still be checked against the resolved subject.
- Shared Work Space eligibility is separate from employment linkage. The current web
  experience supports explicitly eligible unlinked staff with only Home/Me. That native
  option is off by default pending owner confirmation; the policy can represent it without
  fabricating an employee, granting personal routes or assuming access. Unknown linkage denies
  Employee Space; even explicit unlinked eligibility cannot authorize personal features.
- Each route is independently granted and intersects implemented destinations. Direct typed
  route requests do not silently switch spaces. An explicit switch replaces the current route
  and native navigation epoch rather than carrying private detail paths between spaces.

Management's typed route inventory reflects the reviewed web navigation groups (Home, People,
Hiring, Payroll, Business, Dina and account/settings), not implemented iOS features or server
permission keys. In particular, management pay, team records, hiring, attendance, requests,
settings and administration need their own checked capabilities and data/action scope. An
HR product finance destination is not an automatic grant of a separate finance product.
Platform administration is not implied by management eligibility.

## Ownership and future integration

Use the existing session owner and entitlement store, never a second authority owner.
`EntitlementSession` can accept explicit HR space grants from a future verified adapter;
existing callers without them deny spaces. `EntitlementStore.authorityRevision` changes on
every accepted snapshot, even if the session identity and grants are equal, and is cleared when
authority is retired. `HRSpaceNavigation` stores only a bound scope/revision and local route
selection. Its query methods take the **current** store; an old selection cannot authorize
against new authority or after expiry. It cannot construct an entitlement or open a live feature.

Compose this substate inside the existing AppRouter/shell after the reviewed server contract
arrives. Do not mount a second independently trusted router, infer from role text or feed a
copy of a stale store. Keep ProductSwitcher distinct from the HR space selector. On sign-out,
background, account/organization change, permission refresh or revocation, clear the spaces,
native stacks, selection, drafts and scoped data models in the same main-actor transaction.
Upon fresh admission or an explicit space switch, clear protected feature models before
mounting the new route. Use navigationEpoch as a selection isolation signal, not proof that
data was cleared. Feature requests also need own request revisions, subject checks and
post-await authorization fences. A native navigation destination is not a backend grant.

The current generated session authority remains untyped. No route mapping, dashboard grant,
linked subject, expiration or authority revision is invented from that response. The live route
policy stays deny-by-default. The new foundation is not wired to the current app shell and no
native build, API call, write, deployment or live permission change is supplied by it.

## Synthetic acceptance

Focused pure tests cover dual-eligible Management-first, employee-only, management-only,
neither, unknown, unimplemented dashboard, explicit limited unlinked admission off/on,
personal-subject refusal, switched-route epoch changes, cross-space link refusal, hidden HR,
malformed/duplicate grants, same-scope authority refresh, revoked routes, wrong organization,
expiry and sign-out. The eventual combined native proof must also verify data clearing across
space switches and real authorized employee/management journeys in both English and Arabic.
