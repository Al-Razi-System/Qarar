-- An approval is a drawn signature: the old v1 'approve' path is closed. The chair and rapporteur withdraw
-- the minutes themselves and are not offered, nor allowed, a return request.
-- Impact map: docs/engineering/impact/MINUTES_APPROVE_REQUIRES_SIGNATURE_20261210_AR.md
begin;
create extension if not exists pgtap;
select plan(12);
insert into public.organizations(id,code,name_ar) values('89100000-0000-0000-0000-000000000001','s189','المصادقة بالتوقيع');
insert into auth.users(id,email) values
('89100000-0000-0000-0000-000000000011','chair@s189.test'),
('89100000-0000-0000-0000-000000000012','rapporteur@s189.test'),
('89100000-0000-0000-0000-000000000013','member-a@s189.test'),
('89100000-0000-0000-0000-000000000014','member-b@s189.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('89100000-0000-0000-0000-000000000011','89100000-0000-0000-0000-000000000001','chair@s189.test','الرئيس'),
('89100000-0000-0000-0000-000000000012','89100000-0000-0000-0000-000000000001','rapporteur@s189.test','المقرر'),
('89100000-0000-0000-0000-000000000013','89100000-0000-0000-0000-000000000001','member-a@s189.test','العضو أ'),
('89100000-0000-0000-0000-000000000014','89100000-0000-0000-0000-000000000001','member-b@s189.test','العضو ب');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('89100000-0000-0000-0000-000000000021','89100000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('89100000-0000-0000-0000-000000000022','89100000-0000-0000-0000-000000000001','89100000-0000-0000-0000-000000000021','main','المجلس');
update qarar_core.governance_units set minute_approval_rule='all_present_members' where id='89100000-0000-0000-0000-000000000022';
delete from public.roles where organization_id='89100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('89100000-0000-0000-0000-000000000031','89100000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('89100000-0000-0000-0000-000000000032','89100000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('89100000-0000-0000-0000-000000000033','89100000-0000-0000-0000-000000000001','s189_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('89100000-0000-0000-0000-000000000061','89100000-0000-0000-0000-000000000001','89100000-0000-0000-0000-000000000011','89100000-0000-0000-0000-000000000022','89100000-0000-0000-0000-000000000031'),
('89100000-0000-0000-0000-000000000062','89100000-0000-0000-0000-000000000001','89100000-0000-0000-0000-000000000012','89100000-0000-0000-0000-000000000022','89100000-0000-0000-0000-000000000032'),
('89100000-0000-0000-0000-000000000063','89100000-0000-0000-0000-000000000001','89100000-0000-0000-0000-000000000013','89100000-0000-0000-0000-000000000022','89100000-0000-0000-0000-000000000033'),
('89100000-0000-0000-0000-000000000064','89100000-0000-0000-0000-000000000001','89100000-0000-0000-0000-000000000014','89100000-0000-0000-0000-000000000022','89100000-0000-0000-0000-000000000033');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('89100000-0000-0000-0000-000000000081','89100000-0000-0000-0000-000000000001','M189','89100000-0000-0000-0000-000000000022','اجتماع المصادقة بالتوقيع',current_date,'89100000-0000-0000-0000-000000000011','waiting_for_minutes');
update qarar_meetings.meetings set quorum_status='met' where id='89100000-0000-0000-0000-000000000081';
-- The roster is the fixture here; quorum is not under test.
alter table qarar_attendance.attendance_records disable trigger auto_calculate_quorum;
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status,verification_status)
select '89100000-0000-0000-0000-000000000001','89100000-0000-0000-0000-000000000081',m.user_id,m.id,'present','verified'
from qarar_iam.memberships m where m.governance_unit_id='89100000-0000-0000-0000-000000000022';
alter table qarar_attendance.attendance_records enable trigger auto_calculate_quorum;

create temp table t189(k text primary key, v text) on commit drop;
grant all on t189 to authenticated;

set local role authenticated;
-- The rapporteur drafts and submits version 1.
set local "request.jwt.claims"='{"sub":"89100000-0000-0000-0000-000000000012","role":"authenticated"}';
select api_v1.save_meeting_minutes_draft('89100000-0000-0000-0000-000000000081','النسخة الأولى من المحضر قبل استكمال النواقص');
select api_v1.submit_meeting_minutes('89100000-0000-0000-0000-000000000081','النسخة الأولى من المحضر قبل استكمال النواقص',
  (api_v1.get_meeting_minutes('89100000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz);

create function pg_temp.approval(p_user uuid) returns jsonb language sql as $$
  select a from jsonb_array_elements(api_v1.get_meeting_minutes('89100000-0000-0000-0000-000000000081')->'approvals') a where (a->>'user_id')::uuid=p_user $$;

-- Member A: the v1 'approve' no longer approves without a drawing.
set local "request.jwt.claims"='{"sub":"89100000-0000-0000-0000-000000000013","role":"authenticated"}';
select throws_ok($$select api_v1.respond_meeting_minutes_approval((pg_temp.approval('89100000-0000-0000-0000-000000000013')->>'id')::uuid,'approve',null,(pg_temp.approval('89100000-0000-0000-0000-000000000013')->>'updated_at')::timestamptz)$$,
  '22023','المصادقة على المحضر تكون برسم توقيعك في مربع التوقيع.','approving without a drawn signature is refused');
select is(pg_temp.approval('89100000-0000-0000-0000-000000000013')->>'approval_status','pending','and leaves the approval pending');
select is((pg_temp.approval('89100000-0000-0000-0000-000000000013')->>'can_request_return')::boolean,true,'a member is offered a return request');
select lives_ok($$select api_v1.respond_meeting_minutes_approval((pg_temp.approval('89100000-0000-0000-0000-000000000013')->>'id')::uuid,'return','بند التعيينات ناقص في المحضر',(pg_temp.approval('89100000-0000-0000-0000-000000000013')->>'updated_at')::timestamptz)$$,
  'the v1 return path still files a request');
set local "request.jwt.claims"='{"sub":"89100000-0000-0000-0000-000000000014","role":"authenticated"}';
select lives_ok($$select api_v1.sign_meeting_minutes_approval((pg_temp.approval('89100000-0000-0000-0000-000000000014')->>'id')::uuid,'[[[0,0],[10,10]]]'::jsonb,(pg_temp.approval('89100000-0000-0000-0000-000000000014')->>'updated_at')::timestamptz)$$,
  'signing with a drawing still works') ;
select is(pg_temp.approval('89100000-0000-0000-0000-000000000014')->>'approval_status','approved','the drawn signature is recorded');

-- The chair and the rapporteur withdraw the minutes themselves.
set local "request.jwt.claims"='{"sub":"89100000-0000-0000-0000-000000000011","role":"authenticated"}';
select is((pg_temp.approval('89100000-0000-0000-0000-000000000011')->>'can_request_return')::boolean,false,'the chair is not offered a return request');
select is((api_v1.get_meeting_minutes('89100000-0000-0000-0000-000000000081')->>'viewer_can_withdraw')::boolean,true,'the chair is offered withdrawal instead');
select throws_ok($$select api_v2.request_minutes_return_v2((pg_temp.approval('89100000-0000-0000-0000-000000000011')->>'id')::uuid,'أريد تعديل بند التعيينات',null)$$,
  '42501','رئيس المجلس ومقرره يسحبان المحضر للتعديل مباشرة، دون طلب إعادة.','the chair cannot file a return request');
set local "request.jwt.claims"='{"sub":"89100000-0000-0000-0000-000000000012","role":"authenticated"}';
select is((pg_temp.approval('89100000-0000-0000-0000-000000000012')->>'can_request_return')::boolean,false,'the rapporteur is not offered a return request');
select throws_ok($$select api_v1.respond_meeting_minutes_approval((pg_temp.approval('89100000-0000-0000-0000-000000000012')->>'id')::uuid,'return','أريد تعديل بند التعيينات',null)$$,
  '42501',null,'nor through the v1 return path');
reset role;
select is((select count(*)::int from qarar_minutes.minute_return_requests r join qarar_minutes.meeting_minutes mm on mm.id=r.minute_id where mm.meeting_id='89100000-0000-0000-0000-000000000081'),1,'only the member''s request exists');
select * from finish(); rollback;
