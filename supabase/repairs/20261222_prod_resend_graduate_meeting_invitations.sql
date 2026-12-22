-- Owner's request (22 December 2026, early morning): «أعد إرسال الدعوات لمجلس الدراسات العليا». The invitations of
-- MTG-2026-000005 were requested at 05:20 while the WhatsApp number was being re-linked (ready at 05:24), so every
-- delivery with a phone number failed (OPENWA_HTTP_400 / OPENWA_TIMEOUT_AMBIGUOUS). The meeting is now ready_to_start,
-- which send_meeting_invitations_v2 refuses, and there is no resend contract. Re-queue each failed recipient's
-- invitation event with the same payload under a new deduplication key; the notification worker sends it the normal
-- way. Recipients skipped for DESTINATION_INVALID (no phone number) are not re-queued. Idempotent; audited.
\set ON_ERROR_STOP 1
begin;
\set R '00000000-0000-0000-0000-000000000001'
\set M 'f0b3c81d-7ce5-4034-bbcb-776198b070a5'
create temp table requeued(id uuid, recipient text) on commit drop;
with failed as (
  select distinct o.* from qarar_governance.notification_outbox o
  join qarar_governance.notification_deliveries d on d.outbox_event_id=o.id
  where o.organization_id=:'R' and o.aggregate_id=:'M' and o.event_type='meeting.invitation.requested'
    and o.deduplication_key not like '%:resend-%' and d.status='failed'
), ins as (
insert into qarar_governance.notification_outbox(organization_id, aggregate_type, aggregate_id, event_type, payload, deduplication_key)
select organization_id, aggregate_type, aggregate_id, event_type, payload, deduplication_key||':resend-20261222'
from failed f
where not exists (select 1 from qarar_governance.notification_outbox x where x.deduplication_key=f.deduplication_key||':resend-20261222')
returning id, payload->>'recipient_user_id' recipient
)
insert into requeued select id, recipient from ins;
select count(qarar_audit.append_audit_log(:'R','meeting.invitation.resent','meetings',:'M'::uuid,
  jsonb_build_object('outbox_event_id',id,'recipient_user_id',recipient,'reason','أُعيد الإرسال بطلب مالك النظام بعد فشل الإرسال أثناء إعادة ربط رقم واتساب'))) from requeued;
select u.full_name_ar from requeued r join qarar_iam.users u on u.id=r.recipient::uuid order by 1;
\if :{?dry_run}
rollback;
\else
commit;
\endif
