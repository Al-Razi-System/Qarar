-- Owner's instruction (28 December 2026, before the 10:00 meeting): send today's university council invitations again. The
-- WhatsApp page had been frozen since 22 December (container memory limit reached), so all 16 deliveries of MTG-2026-000006
-- ended as OPENWA_TIMEOUT_AMBIGUOUS without leaving the server. Re-queue each failed recipient's invitation once, with the
-- same payload under a new deduplication key; the worker builds the message with the current name and title. The failed
-- reminders are not repeated: the invitation carries the same time and place. Idempotent; audited. -v dry_run=1 rolls back.
\set ON_ERROR_STOP 1
-- -v only_first=1 sends one message, to prove the line works before the rest.
\if :{?only_first}
\set N 1
\else
\set N 100
\endif
begin;
\set R '00000000-0000-0000-0000-000000000001'
\set M '4222332e-4ec8-411a-937e-918e9be49efc'
create temp table requeued(id uuid, recipient text) on commit drop;
with failed as (
  select distinct o.* from qarar_governance.notification_outbox o
  join qarar_governance.notification_deliveries d on d.outbox_event_id=o.id
  where o.organization_id=:'R' and o.aggregate_id=:'M' and o.event_type='meeting.invitation.requested'
    and o.deduplication_key not like '%:resend-%' and d.status='failed'
), ins as (
insert into qarar_governance.notification_outbox(organization_id, aggregate_type, aggregate_id, event_type, payload, deduplication_key)
select organization_id, aggregate_type, aggregate_id, event_type, payload, deduplication_key||':resend-20261228'
from failed f
where not exists (select 1 from qarar_governance.notification_outbox x where x.deduplication_key=f.deduplication_key||':resend-20261228')
order by f.id limit :N
returning id, payload->>'recipient_user_id' recipient
)
insert into requeued select id, recipient from ins;
select count(qarar_audit.append_audit_log(:'R','meeting.invitation.resent','meetings',:'M'::uuid,
  jsonb_build_object('outbox_event_id',id,'recipient_user_id',recipient,'reason','أُعيد الإرسال بطلب مالك النظام بعد فشل الإرسال بسبب توقف خدمة واتساب'))) from requeued;
select u.full_name_ar from requeued r join qarar_iam.users u on u.id=r.recipient::uuid order by 1;
\if :{?dry_run}
rollback;
\else
commit;
\endif
