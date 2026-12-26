# Employee documents: signed-link recovery (#25)

The generated operation `downloadDocument` (`GET /v1/documents/{id}/download`) returns
the same document's signed URL, display filename, and expiry seconds. The server
documents a 300-second storage link. This change does not grant document access,
introduce a route, or change uploads. The management document list also uses the
same read adapter, retaining its existing server scope.

- Only an authorized listed record can be opened; the personal list also checks
  its own employee ID. The list must still admit the document before a copy is
  presented. A refreshed denial closes an already-presented copy.
- Get a fresh link once, for the exact same ID and current session, on Storage
  HTTP 400/401 with the exact machine-readable `InvalidJWT` or `ExpiredToken` code
  (modern `code` or legacy `error` envelope). See [Storage error codes](https://supabase.com/docs/guides/storage/debugging/error-codes)
  and [Storage server code](https://github.com/supabase/storage/blob/master/src/internal/errors/codes.ts).
  A denial, missing record, generic status, offline response, or unknown error
  must not start another signing request. No human-message matching, no infinite
  retry, and no account credentials at the storage origin. Errors and signed
  addresses are not displayed or logged.
- Require a full HTTP 200 result, allowed generated document content type,
  bounded positive size (20 MiB maximum, including streamed bodies with no
  declared length), matching declared length if provided, and a small signature
  check. Use the allowed type's extension and sanitized display label. This
  is a preliminary signature check, not a complete file parser.
- A Documents page leaving the screen cancels an in-flight open. A signed-out,
  canceled, or retired scope cannot present the late answer. Each preview has
  an independent protected temporary folder; closing one does not remove another.
  Launch/sign-out cleanup removes only the app-owned temporary preview root,
  rotates its generation, and prevents late in-flight writes from recreating
  old copies. Copies separately saved by the user are not removed.

Synthetic regression definitions in `DocumentDownloadTests` and
`DocumentsFeatureTests` cover expiration, one retry, a fresh signed link, no
credentials, denial/not-found, malformed/oversize/partial file responses, scope
retirement, foreign records, current-list denial, simultaneous independent
previews and cleanup of old-generation folders without removing an external
copy. Source and portable checks are not evidence of a native build, real
storage service call, or signed-in device journey. Those remain release gates.
