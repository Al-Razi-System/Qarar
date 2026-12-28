-- The attendance of the whole council is saved in one call, the chair and the rapporteur record their own too, and
-- the rapporteur runs the session with the chair. Owner decisions 28 December 2026.
-- Impact map: docs/engineering/impact/RAPPORTEUR_FULL_CONTROL_AND_GROUP_ATTENDANCE_20261228_AR.md
begin;
create extension if not exists pgtap;
select plan(24);

insert into public.organizations(id,code,name_ar) values
('20100000-0000-0000-0000-000000000001','s201','Broadcast'),
('20100000-0000-0000-0000-000000000002','s201b','Other Tenant');
insert into auth.users(id,email) values
('20100000-0000-0000-0000-000000000011','chair@s201.test'),
('20100000-0000-0000-0000-000000000012','rapporteur@s201.test'),
('20100000-0000-0000-0000-000000000013','member@s201.test'),
('20100000-0000-0000-0000-000000000015','admin@s201.test'),
('20100000-0000-0000-0000-000000000016','other@s201b.test');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('20100000-0000-0000-0000-000000000011','20100000-0000-0000-0000-000000000001','chair@s201.test','Council Chair',false),
('20100000-0000-0000-0000-000000000012','20100000-0000-0000-0000-000000000001','rapporteur@s201.test','Council Rapporteur',false),
('20100000-0000-0000-0000-000000000013','20100000-0000-0000-0000-000000000001','member@s201.test','Council Member',false),
('20100000-0000-0000-0000-000000000015','20100000-0000-0000-0000-000000000001','admin@s201.test','System Admin',true),
('20100000-0000-0000-0000-000000000016','20100000-0000-0000-0000-000000000002','other@s201b.test','Other Tenant User',false);
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('20100000-0000-0000-0000-000000000021','20100000-0000-0000-0000-000000000001','council','Council');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar,quorum_percentage) values
('20100000-0000-0000-0000-000000000022','20100000-0000-0000-0000-000000000001','20100000-0000-0000-0000-000000000021','faculty','Faculty Council',50);
delete from public.roles where organization_id='20100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('20100000-0000-0000-0000-000000000031','20100000-0000-0000-0000-000000000001','council_chair','Chair','governance_unit'),
('20100000-0000-0000-0000-000000000032','20100000-0000-0000-0000-000000000001','council_rapporteur','Rapporteur','governance_unit'),
('20100000-0000-0000-0000-000000000033','20100000-0000-0000-0000-000000000001','s201_member','Member','governance_unit');
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
select '20100000-0000-0000-0000-000000000001',v.code,split_part(v.code,'.',1),split_part(v.code,'.',2),'governance_unit',v.code
from (values ('meetings.manage'),('agenda.manage'),('attendance.read'),('attendance.manage'),('attendance.verify'),('attendance.lock'),('quorum.read'),('quorum.manage')) v(code)
on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '20100000-0000-0000-0000-000000000001','20100000-0000-0000-0000-000000000031',id
from public.permissions where organization_id='20100000-0000-0000-0000-000000000001'
 and code in ('meetings.manage','agenda.manage','attendance.read','attendance.manage','attendance.verify','attendance.lock','quorum.read','quorum.manage');
insert into public.role_permissions(organization_id,role_id,permission_id)
select '20100000-0000-0000-0000-000000000001','20100000-0000-0000-0000-000000000032',id
from public.permissions where organization_id='20100000-0000-0000-0000-000000000001'
 and code in ('attendance.read','attendance.verify','attendance.lock','quorum.read','quorum.manage');
insert into public.role_permissions(organization_id,role_id,permission_id)
select '20100000-0000-0000-0000-000000000001','20100000-0000-0000-0000-000000000033',id
from public.permissions where organization_id='20100000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('20100000-0000-0000-0000-000000000061','20100000-0000-0000-0000-000000000001','20100000-0000-0000-0000-000000000011','20100000-0000-0000-0000-000000000022','20100000-0000-0000-0000-000000000031'),
('20100000-0000-0000-0000-000000000062','20100000-0000-0000-0000-000000000001','20100000-0000-0000-0000-000000000012','20100000-0000-0000-0000-000000000022','20100000-0000-0000-0000-000000000032'),
('20100000-0000-0000-0000-000000000063','20100000-0000-0000-0000-000000000001','20100000-0000-0000-0000-000000000013','20100000-0000-0000-0000-000000000022','20100000-0000-0000-0000-000000000033');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('20100000-0000-0000-0000-000000000081','20100000-0000-0000-0000-000000000001','MTG-S201-1','20100000-0000-0000-0000-000000000022','Live meeting',current_date,'20100000-0000-0000-0000-000000000011','ready_to_start');

create function pg_temp.s201_as(p_user text) returns void language sql as
$$ select set_config('request.jwt.claims',json_build_object('sub',p_user,'role','authenticated')::text,true)::text; select null::void $$;
create function pg_temp.s201_token() returns timestamptz language sql security definer as
$$ select updated_at from qarar_meetings.meetings where id='20100000-0000-0000-0000-000000000081' $$;
create function pg_temp.s201_status(p_user uuid) returns text language sql security definer as
$$ select attendance_status||':'||verification_status from qarar_attendance.attendance_records where meeting_id='20100000-0000-0000-0000-000000000081' and user_id=p_user $$;
create function pg_temp.s201_locked() returns boolean language sql security definer as
$$ select attendance_locked_at is not null from qarar_meetings.meetings where id='20100000-0000-0000-0000-000000000081' $$;
create function pg_temp.s201_history() returns bigint language sql security definer as
$$ select count(*) from qarar_audit.audit_logs where organization_id='20100000-0000-0000-0000-000000000001' and action like 'attendance%verif%' $$;
-- One entry for each named member, as the roster screen sends them.
create function pg_temp.s201_entries(p_status text, p_users uuid[]) returns jsonb language sql security definer as
$$ select jsonb_agg(jsonb_build_object('attendance_record_id',id,'status',p_status,'expected_updated_at',updated_at))
   from qarar_attendance.attendance_records where meeting_id='20100000-0000-0000-0000-000000000081' and user_id=any(p_users) $$;
create function pg_temp.s201_save(p_entries jsonb, p_lock boolean) returns jsonb language sql as
$$ select api_v2.record_meeting_attendance_v2('20100000-0000-0000-0000-000000000081',p_entries,p_lock) $$;

set local role authenticated;
select pg_temp.s201_as('20100000-0000-0000-0000-000000000011');
select throws_ok($$ select pg_temp.s201_save('[]',false) $$,'23514',null,'no attendance is recorded before the session opens');
select api_v1.open_meeting_session('20100000-0000-0000-0000-000000000081',pg_temp.s201_token());

-- The rapporteur runs the session with the chair.
select pg_temp.s201_as('20100000-0000-0000-0000-000000000012');
select is((api_v1.get_meeting_session_detail('20100000-0000-0000-0000-000000000081')->'viewer'->>'can_manage_session')::boolean,true,'the rapporteur manages the session');
select is((api_v1.get_meeting_session_detail('20100000-0000-0000-0000-000000000081')->'viewer'->>'can_decide_quorum')::boolean,true,'the rapporteur decides what follows a missing quorum');
select is(api_v1.get_meeting_session_detail('20100000-0000-0000-0000-000000000081')->'viewer'->>'mode','rapporteur','the rapporteur is still shown as the rapporteur');

-- Who may not record.
select pg_temp.s201_as('20100000-0000-0000-0000-000000000013');
select is((api_v1.get_meeting_session_detail('20100000-0000-0000-0000-000000000081')->'viewer'->>'can_manage_session')::boolean,false,'a member does not manage the session');
select throws_ok($$ select pg_temp.s201_save(pg_temp.s201_entries('present',array['20100000-0000-0000-0000-000000000013']::uuid[]),false) $$,'42501',null,'a member cannot record attendance');
select pg_temp.s201_as('20100000-0000-0000-0000-000000000016');
select throws_ok($$ select pg_temp.s201_save('[]',false) $$,'P0002',null,'another tenant cannot see the meeting');

-- A refused entry saves nothing at all.
select pg_temp.s201_as('20100000-0000-0000-0000-000000000012');
select throws_ok($$ select pg_temp.s201_save(pg_temp.s201_entries('present',array['20100000-0000-0000-0000-000000000011']::uuid[]) || jsonb_build_array(jsonb_build_object('attendance_record_id',gen_random_uuid(),'status','present','expected_updated_at',now())),false) $$,'P0002',null,'a name outside the roster is refused');
select is(pg_temp.s201_status('20100000-0000-0000-0000-000000000011'),'pending:unclaimed','and nobody in that request was recorded');
select throws_ok($$ select pg_temp.s201_save(pg_temp.s201_entries('late',array['20100000-0000-0000-0000-000000000013']::uuid[]),false) $$,'22023',null,'only present, excused or absent');
select throws_ok($$ select pg_temp.s201_save(jsonb_build_array((pg_temp.s201_entries('present',array['20100000-0000-0000-0000-000000000013']::uuid[])->0) || '{"expected_updated_at":"2020-01-01T00:00:00Z"}'),false) $$,'PT409',null,'a stale screen does not overwrite');
select throws_ok($$ select pg_temp.s201_save(pg_temp.s201_entries('present',array['20100000-0000-0000-0000-000000000011']::uuid[]),true) $$,'23514',null,'the roster is not locked while a member has no status');
select is(pg_temp.s201_status('20100000-0000-0000-0000-000000000011'),'pending:unclaimed','and the refused lock saved nothing');

-- The rapporteur records several members at once, themself included.
select is((pg_temp.s201_save(pg_temp.s201_entries('present',array['20100000-0000-0000-0000-000000000012','20100000-0000-0000-0000-000000000013']::uuid[]),false)->>'saved_count')::int,2,'several members are recorded in one call');
select is(pg_temp.s201_status('20100000-0000-0000-0000-000000000012'),'present:verified','the rapporteur recorded their own attendance');
select is(pg_temp.s201_status('20100000-0000-0000-0000-000000000013'),'present:verified','and the member''s');
select is((pg_temp.s201_save(pg_temp.s201_entries('present',array['20100000-0000-0000-0000-000000000012','20100000-0000-0000-0000-000000000013']::uuid[]),false)->>'saved_count')::int,0,'saving the same answer again records nothing twice');
select is((pg_temp.s201_save(pg_temp.s201_entries('excused',array['20100000-0000-0000-0000-000000000013']::uuid[]),false)->>'saved_count')::int,1,'a recorded member is corrected before the lock');

-- The chair records themself and locks in the same call.
select pg_temp.s201_as('20100000-0000-0000-0000-000000000011');
select is((pg_temp.s201_save(pg_temp.s201_entries('present',array['20100000-0000-0000-0000-000000000011']::uuid[]),true)->>'attendance_locked')::boolean,true,'the chair records themself and locks the roster');
select is(pg_temp.s201_status('20100000-0000-0000-0000-000000000011'),'present:verified','the chair is present');
select is(pg_temp.s201_locked(),true,'the roster is locked');
select is(split_part(pg_temp.s201_status('20100000-0000-0000-0000-000000000013'),':',1),'excused','the last correction stands');
select ok(pg_temp.s201_history() >= 4,'every recorded answer is audited');
select throws_ok($$ select pg_temp.s201_save(pg_temp.s201_entries('absent',array['20100000-0000-0000-0000-000000000013']::uuid[]),false) $$,'PT409',null,'nothing changes after the lock');

select * from finish();
rollback;
