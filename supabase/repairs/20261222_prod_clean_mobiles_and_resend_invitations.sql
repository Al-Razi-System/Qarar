-- Owner's approval (22 December 2026): three graduate council members' mobile numbers were stored with invisible
-- bidi marks (U+2066/U+2069) and spaces, so their invitations for MTG-2026-000005 were skipped as DESTINATION_INVALID.
-- Clean the numbers through api_v1.admin_update_user_profile as the system administrator (audited), then re-queue
-- their skipped invitation events under a new deduplication key. Idempotent.
\set ON_ERROR_STOP 1
begin;
\set R '00000000-0000-0000-0000-000000000001'
\set M 'f0b3c81d-7ce5-4034-bbcb-776198b070a5'
select id as admin_id from qarar_iam.users where organization_id=:'R' and email='system.admin@demo.qarar.local' \gset
create temp table fix(user_id uuid, mobile text) on commit drop;
insert into fix select id, '+'||regexp_replace(mobile,'[^0-9]','','g') from qarar_iam.users
 where organization_id=:'R' and mobile ~ '[^0-9+]' and id in ('d6a4bdbf-17c9-4a11-89a7-97511649df45','1f7d2d0a-abab-45d9-8485-6b740836e8b7','b68e22f0-f657-4fe2-a135-456ccc2b5586');
grant select on fix to authenticated;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub',:'admin_id','role','authenticated')::text, true) \gset ignore_
select count(api_v1.admin_update_user_profile(user_id, null, null, null, mobile, null)) as cleaned from fix;
reset role;
create temp table requeued(id uuid, recipient text) on commit drop;
with skipped as (
  select distinct o.* from qarar_governance.notification_outbox o
  join qarar_governance.notification_deliveries d on d.outbox_event_id=o.id
  where o.organization_id=:'R' and o.aggregate_id=:'M' and o.event_type='meeting.invitation.requested'
    and o.deduplication_key not like '%:resend-%' and d.status='skipped' and d.last_error_code='DESTINATION_INVALID'
    and (o.payload->>'recipient_user_id')::uuid in (select id from qarar_iam.users where mobile ~ '^\+[1-9][0-9]{7,14}$')
), ins as (
  insert into qarar_governance.notification_outbox(organization_id, aggregate_type, aggregate_id, event_type, payload, deduplication_key)
  select organization_id, aggregate_type, aggregate_id, event_type, payload, deduplication_key||':resend-20261222'
  from skipped s where not exists (select 1 from qarar_governance.notification_outbox x where x.deduplication_key=s.deduplication_key||':resend-20261222')
  returning id, payload->>'recipient_user_id' recipient
)
insert into requeued select id, recipient from ins;
select count(qarar_audit.append_audit_log(:'R','meeting.invitation.resent','meetings',:'M'::uuid,
  jsonb_build_object('outbox_event_id',id,'recipient_user_id',recipient,'reason','أُعيد الإرسال بموافقة مالك النظام بعد تنظيف رقم الجوال'))) from requeued;
select u.full_name_ar, u.mobile from requeued r join qarar_iam.users u on u.id=r.recipient::uuid order by 1;
\if :{?dry_run}
rollback;
\else
commit;
\endif
