# Chair approval before all signatures, and cancelling a return request (api_v2)

Owner decisions: 8 and 9 December 2026. Impact map:
`docs/engineering/impact/MINUTES_CHAIR_APPROVAL_BEFORE_ALL_SIGNATURES_20261209_AR.md`.

`approve_minutes_before_all_signatures_v2(p_meeting_id uuid, p_reason text, p_expected_updated_at timestamptz)`
lets a holder of the `council_chair` role in the meeting's council approve minutes that
are `ready_for_approval` before every attendee has signed. Required: the caller has
signed; at least one rapporteur has signed and no attending chair or rapporteur is
unsigned; the signed approvals are at least half of all approvals; no return request is
pending; a reason of at least 5 characters; `p_expected_updated_at` equal to the minutes'
`updated_at`. Errors: `42501` (not the chair), `22023` (reason), `23514` (a condition is
unmet, or the minutes are not out for signature), `PT409` (stale copy), `P0002`.

Effects, in one transaction: the minutes become `approved` with
`approval_basis = 'chair_before_all_signatures'`, the approving user, the reason and the
signed/total counts; the meeting becomes `closed` with a status-history row; decisions
are approved and listed topics released exactly as when the last signature arrives;
audit event `minutes.approve.before_all_signatures`; every attendee who has not signed
is notified in-app. Returns `{minute_id, meeting_id, status, meeting_closed, signed, total, topic_release}`.

After such an approval `sign_meeting_minutes_approval` (api_v1, unchanged signature)
still accepts the pending attendees' signatures. A late signature is stored on the
approval, audited as `minutes.approval.sign_late`, returns `late: true`, and changes
neither the minutes nor the meeting. Return requests and withdrawal stay unavailable.

`cancel_minutes_return_request_v2(p_request_id uuid, p_expected_updated_at timestamptz)`
lets the requester cancel their own pending return request (`status = 'cancelled'`).
Errors: `42501` (not the requester), `23514` (already settled), `PT409`, `P0002`. The
chair and rapporteur are notified; audit event `minutes.return.cancel`.

`get_meeting_minutes` adds, without changing existing keys: `approval_basis`,
`chair_approval_reason`, `chair_approval_signed_count`, `chair_approval_total_count`,
`chair_approved_by_name_ar`; `early_approval` while the minutes are out for signature
(`{is_chair, can_approve, total, signed, needed, viewer_signed, rapporteur_signed,
leaders_pending, pending_returns}`); and `can_cancel` on each return request.

Not covered: a vice-chair presiding over a session has no authority here, because the
system records neither the role nor who presided.

## Closed on 10 December 2026

- `api_v1.respond_meeting_minutes_approval` with `p_decision = 'approve'` raises `22023`
  («المصادقة على المحضر تكون برسم توقيعك في مربع التوقيع.»); approve with
  `api_v1.sign_meeting_minutes_approval` and a drawn signature. `'return'` still files a request.
- `request_minutes_return` (v1 `'return'` and `api_v2.request_minutes_return_v2`) raises `42501` for the
  council chair and rapporteur, who withdraw the minutes with `withdraw_minutes_for_edit_v2`;
  `get_meeting_minutes` returns `can_request_return = false` on their own approval.
