-- The council chair may approve the minutes before every attendee signs, once the chair, the rapporteur and at
-- least half of the attendees have signed; the others may sign later. A signer may cancel their own return request.
-- Owner decisions: 8 and 9 December 2026.
-- Impact map: docs/engineering/impact/MINUTES_CHAIR_APPROVAL_BEFORE_ALL_SIGNATURES_20261209_AR.md
begin;
create extension if not exists pgtap;
select plan(34);
insert into public.organizations(id,code,name_ar) values('87100000-0000-0000-0000-000000000001','s187','اعتماد الرئيس');
insert into auth.users(id,email) values
('87100000-0000-0000-0000-000000000011','chair@s187.test'),
('87100000-0000-0000-0000-000000000012','rapporteur@s187.test'),
('87100000-0000-0000-0000-000000000013','member-a@s187.test'),
('87100000-0000-0000-0000-000000000014','member-b@s187.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('87100000-0000-0000-0000-000000000011','87100000-0000-0000-0000-000000000001','chair@s187.test','الرئيس'),
('87100000-0000-0000-0000-000000000012','87100000-0000-0000-0000-000000000001','rapporteur@s187.test','المقرر'),
('87100000-0000-0000-0000-000000000013','87100000-0000-0000-0000-000000000001','member-a@s187.test','العضو أ'),
('87100000-0000-0000-0000-000000000014','87100000-0000-0000-0000-000000000001','member-b@s187.test','العضو ب');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('87100000-0000-0000-0000-000000000021','87100000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('87100000-0000-0000-0000-000000000022','87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000021','main','المجلس');
update qarar_core.governance_units set minute_approval_rule='all_present_members' where id='87100000-0000-0000-0000-000000000022';
delete from public.roles where organization_id='87100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('87100000-0000-0000-0000-000000000031','87100000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('87100000-0000-0000-0000-000000000032','87100000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('87100000-0000-0000-0000-000000000033','87100000-0000-0000-0000-000000000001','s187_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('87100000-0000-0000-0000-000000000061','87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000011','87100000-0000-0000-0000-000000000022','87100000-0000-0000-0000-000000000031'),
('87100000-0000-0000-0000-000000000062','87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000012','87100000-0000-0000-0000-000000000022','87100000-0000-0000-0000-000000000032'),
('87100000-0000-0000-0000-000000000063','87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000013','87100000-0000-0000-0000-000000000022','87100000-0000-0000-0000-000000000033'),
('87100000-0000-0000-0000-000000000064','87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000014','87100000-0000-0000-0000-000000000022','87100000-0000-0000-0000-000000000033');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('87100000-0000-0000-0000-000000000081','87100000-0000-0000-0000-000000000001','M187','87100000-0000-0000-0000-000000000022','اجتماع طلب الإعادة',current_date,'87100000-0000-0000-0000-000000000011','waiting_for_minutes');
update qarar_meetings.meetings set quorum_status='met' where id='87100000-0000-0000-0000-000000000081';
-- The roster is the fixture here; quorum is not under test.
alter table qarar_attendance.attendance_records disable trigger auto_calculate_quorum;
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status,verification_status)
select '87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000081',m.user_id,m.id,'present','verified'
from qarar_iam.memberships m where m.governance_unit_id='87100000-0000-0000-0000-000000000022';
alter table qarar_attendance.attendance_records enable trigger auto_calculate_quorum;

create temp table t187(k text primary key, v text) on commit drop;
grant all on t187 to authenticated;
-- Two more attendees: six in all, so half is three.
insert into auth.users(id,email) values('87100000-0000-0000-0000-000000000015','member-c@s187.test'),('87100000-0000-0000-0000-000000000016','member-d@s187.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('87100000-0000-0000-0000-000000000015','87100000-0000-0000-0000-000000000001','member-c@s187.test','العضو ج'),
('87100000-0000-0000-0000-000000000016','87100000-0000-0000-0000-000000000001','member-d@s187.test','العضو د');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('87100000-0000-0000-0000-000000000065','87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000015','87100000-0000-0000-0000-000000000022','87100000-0000-0000-0000-000000000033'),
('87100000-0000-0000-0000-000000000066','87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000016','87100000-0000-0000-0000-000000000022','87100000-0000-0000-0000-000000000033');
alter table qarar_attendance.attendance_records disable trigger auto_calculate_quorum;
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status,verification_status)
select '87100000-0000-0000-0000-000000000001','87100000-0000-0000-0000-000000000081',m.user_id,m.id,'present','verified'
from qarar_iam.memberships m where m.id in ('87100000-0000-0000-0000-000000000065','87100000-0000-0000-0000-000000000066');
alter table qarar_attendance.attendance_records enable trigger auto_calculate_quorum;

-- Helpers run as the calling user.
create function pg_temp.minutes() returns jsonb language sql as $$select api_v1.get_meeting_minutes('87100000-0000-0000-0000-000000000081')$$;
create function pg_temp.sign_mine() returns jsonb language sql as $$
  select api_v1.sign_meeting_minutes_approval((a->>'id')::uuid,'[[[0,0],[10,10]]]'::jsonb,(a->>'updated_at')::timestamptz)
  from jsonb_array_elements(pg_temp.minutes()->'approvals') a where (a->>'can_respond')::boolean $$;
create function pg_temp.approve_early(p_reason text default 'تأخر بعض الأعضاء عن التوقيع والقرارات عاجلة') returns jsonb language sql as $$
  select api_v2.approve_minutes_before_all_signatures_v2('87100000-0000-0000-0000-000000000081',p_reason,(pg_temp.minutes()->>'updated_at')::timestamptz) $$;
grant execute on all functions in schema pg_temp to authenticated;

set local role authenticated;
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000012","role":"authenticated"}';
select api_v1.save_meeting_minutes_draft('87100000-0000-0000-0000-000000000081','نص المحضر النهائي لاجتماع اعتماد الرئيس');
select api_v1.submit_meeting_minutes('87100000-0000-0000-0000-000000000081','نص المحضر النهائي لاجتماع اعتماد الرئيس',(pg_temp.minutes()->>'updated_at')::timestamptz);

-- The chair before anyone signed.
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000011","role":"authenticated"}';
select is((pg_temp.minutes()#>>'{early_approval,needed}')::int,3,'half of six attendees is three');
select ok(not (pg_temp.minutes()#>>'{early_approval,can_approve}')::boolean,'the chair is not offered approval before signing');
select throws_ok($$select pg_temp.approve_early()$$,'23514',null,'the chair must sign before approving');
select lives_ok($$select pg_temp.sign_mine()$$,'the chair signs');
select throws_ok($$select pg_temp.approve_early()$$,'23514',null,'the rapporteur must sign before the chair approves');
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000012","role":"authenticated"}';
select lives_ok($$select pg_temp.sign_mine()$$,'the rapporteur signs');
select throws_ok($$select pg_temp.approve_early()$$,'42501',null,'the rapporteur cannot approve before all signatures');
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000011","role":"authenticated"}';
select throws_ok($$select pg_temp.approve_early()$$,'23514',null,'two of six is below half');

-- Member A asks for a return; member B signs: three of six.
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000013","role":"authenticated"}';
insert into t187 select 'request', api_v2.request_minutes_return_v2((a->>'id')::uuid,'بند التعيينات ناقص في المحضر',(a->>'updated_at')::timestamptz)->>'request_id'
from jsonb_array_elements(pg_temp.minutes()->'approvals') a where (a->>'can_respond')::boolean;
select ok((select (r->>'can_cancel')::boolean from jsonb_array_elements(pg_temp.minutes()->'return_requests') r),'the requester is offered to cancel the pending request');
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000014","role":"authenticated"}';
select lives_ok($$select pg_temp.sign_mine()$$,'member B signs');
select throws_ok($$select api_v2.cancel_minutes_return_request_v2((select v::uuid from t187 where k='request'),null)$$,'42501',null,'another member cannot cancel the request');
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000011","role":"authenticated"}';
select throws_ok($$select pg_temp.approve_early()$$,'23514',null,'a pending return request blocks the approval');
select throws_ok($$select api_v2.cancel_minutes_return_request_v2((select v::uuid from t187 where k='request'),null)$$,'42501',null,'the chair decides a request but does not cancel it');
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000013","role":"authenticated"}';
select throws_ok($$select api_v2.cancel_minutes_return_request_v2((select v::uuid from t187 where k='request'),'2000-01-01'::timestamptz)$$,'PT409',null,'a stale request is not cancelled');
select lives_ok($$select api_v2.cancel_minutes_return_request_v2((select v::uuid from t187 where k='request'),(select (r->>'updated_at')::timestamptz from jsonb_array_elements(pg_temp.minutes()->'return_requests') r))$$,'the requester cancels their own request');
select is((select r->>'status' from jsonb_array_elements(pg_temp.minutes()->'return_requests') r),'cancelled','the request is recorded as cancelled');
select throws_ok($$select api_v2.cancel_minutes_return_request_v2((select v::uuid from t187 where k='request'),null)$$,'23514',null,'a settled request is not cancelled again');
select throws_ok($$select pg_temp.approve_early()$$,'42501',null,'a member cannot approve before all signatures');

-- The chair approves with three of six.
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000011","role":"authenticated"}';
select ok((pg_temp.minutes()#>>'{early_approval,can_approve}')::boolean,'the chair is offered approval once the conditions hold');
select throws_ok($$select pg_temp.approve_early('قصير')$$,'22023',null,'the approval needs a written reason');
select throws_ok($$select api_v2.approve_minutes_before_all_signatures_v2('87100000-0000-0000-0000-000000000081','تأخر بعض الأعضاء عن التوقيع','2000-01-01'::timestamptz)$$,'PT409',null,'a stale copy of the minutes is not approved');
insert into t187 select 'updated_at', pg_temp.minutes()->>'updated_at';
select lives_ok($$select pg_temp.approve_early()$$,'the chair approves before all signatures');
select is(pg_temp.minutes()->>'status','approved','the minutes are approved');
select is(pg_temp.minutes()->>'approval_basis','chair_before_all_signatures','the approval names its basis');
select is((pg_temp.minutes()->>'chair_approval_signed_count')||'/'||(pg_temp.minutes()->>'chair_approval_total_count'),'3/6','the approval records how many had signed');
select is(pg_temp.minutes()->>'chair_approved_by_name_ar','الرئيس','the approval names the chair');
select throws_ok($$select pg_temp.approve_early()$$,'23514',null,'approved minutes are not approved again');
select throws_ok($$select api_v2.withdraw_minutes_for_edit_v2('87100000-0000-0000-0000-000000000081','سحب بعد الاعتماد',(pg_temp.minutes()->>'updated_at')::timestamptz)$$,'23514',null,'approved minutes are not withdrawn');
reset role;
select is((select status from qarar_meetings.meetings where id='87100000-0000-0000-0000-000000000081'),'closed','the meeting closes');
select is((select count(*)::int from qarar_governance.user_notifications where source_type='minutes_chair_approval' and user_id in ('87100000-0000-0000-0000-000000000013','87100000-0000-0000-0000-000000000015','87100000-0000-0000-0000-000000000016')),3,'those who have not signed are told');
select is((select count(*)::int from qarar_audit.audit_logs where action='minutes.approve.before_all_signatures' and organization_id='87100000-0000-0000-0000-000000000001'),1,'the approval is audited');
insert into t187 select 'approved_at', approved_at::text from qarar_minutes.meeting_minutes where meeting_id='87100000-0000-0000-0000-000000000081';

-- Member C signs afterwards; member A cannot ask for a return any more.
set local role authenticated;
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000015","role":"authenticated"}';
select lives_ok($$select pg_temp.sign_mine()$$,'a member signs after the approval');
set local "request.jwt.claims"='{"sub":"87100000-0000-0000-0000-000000000013","role":"authenticated"}';
select throws_ok($$select api_v2.request_minutes_return_v2((select (a->>'id')::uuid from jsonb_array_elements(pg_temp.minutes()->'approvals') a where (a->>'is_mine')::boolean),'طلب بعد الاعتماد',null)$$,'23514',null,'no return request after the approval');
reset role;
select ok((select status='approved' and approved_at::text=(select v from t187 where k='approved_at') and chair_approval_signed_count=3
  and (select count(*) from qarar_minutes.minute_approvals a where a.minute_id=mm.id and a.approval_status='approved')=4
  from qarar_minutes.meeting_minutes mm where meeting_id='87100000-0000-0000-0000-000000000081'),'a late signature is kept and changes nothing in the approval');
select * from finish(); rollback;
