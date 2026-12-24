# Employee read-only integration gates (#18, #21, #24)

This is a review candidate using the pinned public contract. It does not establish live staging
availability or authorize any real employee operation.

## What is implemented

- The generated own-profile read maps only display information after checking the authenticated
  user, organization, and person match the current session. Contact and emergency-contact fields
  are not retained in the Home projection. Role labels never grant permission.
- The Home identity and Leave models require explicit scoped grants. Unknown grants make no
  request. A scope or grant change invalidates outstanding loads and clears visible prior data.
- The Leave model distinguishes a complete empty result from an unavailable/incomplete received
  window. Local search and reveal-more work only on the received set; they do not invent a cursor.
  Own employee identifiers are checked on every returned row. Verified zero and unavailable are
  distinct values in fixture tests.
- The native read-only views use the reviewed shared components and EN/AR string catalog.
- The generated own-Leave request is exercised through an internal DEBUG synthetic transport
  seam with personal scope and typed status; the public runtime method is held unavailable.
- Mobile configuration validation handles supported/recommended/required update and maintenance
  outcomes from a positively identified iOS fixture. Runtime config remains unavailable.

## Held until upstream contract review

1. #18: the checked-in config operation has no typed platform parameter. The client must not
   rely on an omitted platform or accept another platform's version configuration.
2. #21: dashboard aggregate and pending-approval fields need an authoritative, permission-scoped
   source and explicit trustworthy unavailable-versus-zero semantics. Until then the aggregate
   operation is not invoked and no metric is displayed as verified.
3. #24: the received request window lacks explicit cursor/completeness and resolved-subject proof.
   Numeric balance and workday values also need trustworthy source validation. Live history and
   numeric display remain held; the UI cannot claim full history or a trustworthy zero.
4. #16: the current session authority object does not define typed product/capability or own
   employee identity grants. The shell must remain closed to these routes until authoritative
   grants are available. Do not use role names or assume that a person ID is an employee ID.

## Evidence required

Integrate the session middleware (#15), authorized routing (#16/#17), and shared localization
with this branch. Run generated fixture/transport tests and the cross-feature session/account
switch tests on the approved native gate. Recheck the corrected upstream export before enabling
live requests. Use only approved fake staging accounts and read-only smoke steps. No fixture,
build, or screenshot is live staging proof.
