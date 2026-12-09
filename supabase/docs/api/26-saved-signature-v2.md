# Saved signature (api_v2)

Authenticated active users keep one drawn signature of their own and reuse it when
signing minutes. No target user or organization argument exists, and no IAM or council
role is required. Temporary password-gated accounts cannot use these contracts. Direct
table access is denied. Owner decision: 9 December 2026; impact map:
`docs/engineering/impact/SAVED_SIGNATURE_20261209_AR.md`.

`get_my_signature_v2()` returns `{revision, has_signature, strokes}`. An account that
never saved a signature returns revision zero and null strokes.

`set_my_signature_v2(p_strokes jsonb, p_expected_revision integer, p_request_id uuid)`
returns `{saved: true, revision, has_signature}`. `p_strokes` uses the minutes signing
format: a non-empty array of strokes, each an array of at least two `[x, y]` points,
at most 150000 characters as text. Null removes the signature while retaining its
revision. Invalid input returns `22023`. A stale revision or a changed replay payload
returns `PT409`/HTTP 409. Repeating the latest identical request returns its receipt
without writing. Writes lock the current user's row and append an actor-bound audit
event (`iam.self.signature_update` / `iam.self.signature_remove`) that carries the
revision and request id, never the drawing.

The signing contracts are unchanged. The dashboard copies the saved drawing into the
signing pad only when the user presses «استخدام توقيعي المحفوظ», and sends it with
«توقيع ومصادقة» like a hand-drawn one, so every signed minute stores its own copy.
No table references the saved signature; changing or deleting it never alters a
signed document.

`/api/account/signature`: GET returns the current user's signature with
`private, no-store`. PUT takes JSON `{revision, request_id, strokes}`; DELETE takes
`{revision, request_id}`. A supplied `user_id` is rejected. Writes enforce trusted
origin, the session, and a 160KiB body limit. UI mutations stop after an uncertain
result until the signature is read again.
