-- Meeting assignments wait for the approved minutes, then the council chair sends them (owner, 22 December 2026).
-- Fixtures follow 104_meeting_assignment_test.sql.
begin;
create extension if not exists pgtap;
select plan(14);
insert into public.organizations(id,code,name_ar) values
('a5000000-0000-0000-0000-000000000001','s104','Assignment'),
('a5000000-0000-0000-0000-000000000002','s104b','Other Tenant');
insert into auth.users(id,email) values
('a5000000-0000-0000-0000-000000000011','chair@s104.test'),
('a5000000-0000-0000-0000-000000000012','rapporteur@s104.test'),
('a5000000-0000-0000-0000-000000000013','member@s104.test'),
('a5000000-0000-0000-0000-000000000014','planner@s104.test'),
('a5000000-0000-0000-0000-000000000015','admin@s104.test'),
('a5000000-0000-0000-0000-000000000016','other@s104b.test');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('a5000000-0000-0000-0000-000000000011','a5000000-0000-0000-0000-000000000001','chair@s104.test','Council Chair',false),
('a5000000-0000-0000-0000-000000000012','a5000000-0000-0000-0000-000000000001','rapporteur@s104.test','Council Rapporteur',false),
('a5000000-0000-0000-0000-000000000013','a5000000-0000-0000-0000-000000000001','member@s104.test','Council Member',false),
('a5000000-0000-0000-0000-000000000014','a5000000-0000-0000-0000-000000000001','planner@s104.test','University Planner',false),
('a5000000-0000-0000-0000-000000000015','a5000000-0000-0000-0000-000000000001','admin@s104.test','System Admin',true),
('a5000000-0000-0000-0000-000000000016','a5000000-0000-0000-0000-000000000002','other@s104b.test','Other Tenant User',false);
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('a5000000-0000-0000-0000-000000000021','a5000000-0000-0000-0000-000000000001','council','Council');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar,quorum_percentage) values
('a5000000-0000-0000-0000-000000000022','a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000021','faculty','Faculty Council',50),
('a5000000-0000-0000-0000-000000000023','a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000021','registry','Registry Office',50);
delete from public.roles where organization_id='a5000000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('a5000000-0000-0000-0000-000000000031','a5000000-0000-0000-0000-000000000001','council_chair','Chair','governance_unit'),
('a5000000-0000-0000-0000-000000000032','a5000000-0000-0000-0000-000000000001','council_rapporteur','Rapporteur','governance_unit'),
('a5000000-0000-0000-0000-000000000033','a5000000-0000-0000-0000-000000000001','s104_member','Member','governance_unit');
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
select 'a5000000-0000-0000-0000-000000000001',v.code,split_part(v.code,'.',1),split_part(v.code,'.',2),'governance_unit',v.code
from (values ('meetings.manage'),('agenda.manage'),('attendance.read'),('attendance.manage'),('attendance.verify'),('attendance.lock'),('quorum.read'),('quorum.manage')) v(code)
on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000031',id
from public.permissions where organization_id='a5000000-0000-0000-0000-000000000001'
 and code in ('meetings.manage','agenda.manage','attendance.read','attendance.manage','attendance.verify','attendance.lock','quorum.read','quorum.manage');
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'a5000000-0000-0000-0000-000000000001',r.role_id,p.id
from public.permissions p
cross join (values ('a5000000-0000-0000-0000-000000000032'::uuid),('a5000000-0000-0000-0000-000000000033'::uuid)) r(role_id)
where p.organization_id='a5000000-0000-0000-0000-000000000001' and p.code in ('attendance.read','quorum.read');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('a5000000-0000-0000-0000-000000000061','a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000011','a5000000-0000-0000-0000-000000000022','a5000000-0000-0000-0000-000000000031'),
('a5000000-0000-0000-0000-000000000062','a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000012','a5000000-0000-0000-0000-000000000022','a5000000-0000-0000-0000-000000000032'),
('a5000000-0000-0000-0000-000000000063','a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000013','a5000000-0000-0000-0000-000000000022','a5000000-0000-0000-0000-000000000033');
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('a5000000-0000-0000-0000-000000000071','a5000000-0000-0000-0000-000000000001','TOP-S102-1','Plan','a5000000-0000-0000-0000-000000000022','a5000000-0000-0000-0000-000000000012','approved'),
('a5000000-0000-0000-0000-000000000072','a5000000-0000-0000-0000-000000000001','TOP-S102-2','Budget','a5000000-0000-0000-0000-000000000022','a5000000-0000-0000-0000-000000000012','approved'),
('a5000000-0000-0000-0000-000000000073','a5000000-0000-0000-0000-000000000001','TOP-S102-3','Next meeting topic','a5000000-0000-0000-0000-000000000022','a5000000-0000-0000-0000-000000000012','approved');
-- M1 runs now; M2 has not started.
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('a5000000-0000-0000-0000-000000000081','a5000000-0000-0000-0000-000000000001','MTG-S102-1','a5000000-0000-0000-0000-000000000022','Live meeting',current_date,'a5000000-0000-0000-0000-000000000011','ready_to_start'),
('a5000000-0000-0000-0000-000000000082','a5000000-0000-0000-0000-000000000001','MTG-S102-2','a5000000-0000-0000-0000-000000000022','Next meeting',current_date+7,'a5000000-0000-0000-0000-000000000011','ready_to_start');
insert into public.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('a5000000-0000-0000-0000-000000000091','a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000081','a5000000-0000-0000-0000-000000000071',1),
('a5000000-0000-0000-0000-000000000092','a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000081','a5000000-0000-0000-0000-000000000072',2),
('a5000000-0000-0000-0000-000000000093','a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000082','a5000000-0000-0000-0000-000000000073',1);

create function pg_temp.s104_as(p_user text) returns void language sql as
$$ select set_config('request.jwt.claims',json_build_object('sub',p_user,'role','authenticated')::text,true)::text; select null::void $$;
create function pg_temp.s104_meeting_token() returns timestamptz language sql security definer as
$$ select updated_at from qarar_meetings.meetings where id='a5000000-0000-0000-0000-000000000081' $$;
create function pg_temp.s104_item_token(p_id uuid) returns timestamptz language sql security definer as
$$ select updated_at from qarar_meetings.agenda_items where id=p_id $$;
-- Item 1 has the decision the rapporteur drafted in the room; item 2 has none.
insert into qarar_decisions.decisions(id,organization_id,decision_no,topic_id,meeting_id,agenda_item_id,governance_unit_id,decision_text,decision_status,requires_approval,issued_by_user_id) values
('a5000000-0000-0000-0000-0000000000a1','a5000000-0000-0000-0000-000000000001','DEC-S104-1','a5000000-0000-0000-0000-000000000071','a5000000-0000-0000-0000-000000000081','a5000000-0000-0000-0000-000000000091','a5000000-0000-0000-0000-000000000022','Approve the plan as presented.','ready_for_approval',true,'a5000000-0000-0000-0000-000000000012');
-- The roster the meeting will run with (the attendance triggers resolve the chair's tenant).
create function pg_temp.s104_seat_roster() returns void language sql security definer as
$$ insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status) values
('a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000081','a5000000-0000-0000-0000-000000000011','a5000000-0000-0000-0000-000000000061','present'),
('a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000081','a5000000-0000-0000-0000-000000000012','a5000000-0000-0000-0000-000000000062','present'),
('a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000081','a5000000-0000-0000-0000-000000000013','a5000000-0000-0000-0000-000000000063','present') $$;
create function pg_temp.s104_audits(p_action text) returns bigint language sql security definer as
$$ select count(*) from qarar_audit.audit_logs where action=p_action and organization_id='a5000000-0000-0000-0000-000000000001' $$;
create function pg_temp.s104_task(p_assignment uuid) returns jsonb language sql security definer as
$$ select coalesce((select to_jsonb(t) from qarar_execution.action_items t where meeting_assignment_id=p_assignment),'{}'::jsonb) $$;
create function pg_temp.s104_assignment(p_id uuid) returns jsonb language sql as
$$ select a from jsonb_array_elements(api_v2.list_meeting_assignments_v2('a5000000-0000-0000-0000-000000000081')->'assignments') a where a->>'id'=p_id::text $$;
create function pg_temp.s104_decision_status() returns text language sql security definer as
$$ select decision_status from qarar_decisions.decisions where id='a5000000-0000-0000-0000-0000000000a1' $$;
-- A task written straight into execution, outside the room.
create function pg_temp.s104_raw_task(p_assignment uuid) returns void language sql security definer as
$$ insert into qarar_execution.action_items(organization_id,action_no,decision_id,topic_id,assigned_unit_id,title_ar,meeting_assignment_id)
   values('a5000000-0000-0000-0000-000000000001','TSK-RAW-'||gen_random_uuid(),'a5000000-0000-0000-0000-0000000000a1','a5000000-0000-0000-0000-000000000071','a5000000-0000-0000-0000-000000000023','Raw task',p_assignment) $$;
create function pg_temp.s104_reject_decision() returns void language sql security definer as
$$ update qarar_decisions.decisions set decision_status='rejected' where id='a5000000-0000-0000-0000-0000000000a1' $$;
create function pg_temp.s104_close_meeting() returns void language sql security definer as
$$ set local session_replication_role=replica;
   update qarar_meetings.meetings set status='closed' where id='a5000000-0000-0000-0000-000000000081';
   set local session_replication_role=origin $$;
create function pg_temp.s104_add_responsible() returns void language sql security definer as
$$ insert into qarar_core.organizational_unit_responsibles(
     organization_id,governance_unit_id,user_id,reason,created_by_user_id
   ) values(
     'a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000023',
     'a5000000-0000-0000-0000-000000000014','Explicit test responsibility',
     'a5000000-0000-0000-0000-000000000011'
   ) $$;
create function pg_temp.s104_batch_assignment_count(p_batch uuid) returns bigint language sql security definer as
$$ select count(*) from qarar_meetings.meeting_assignments where assignment_batch_id=p_batch $$;
create function pg_temp.s104_batch_task_count(p_batch uuid) returns bigint language sql security definer as
$$ select count(*) from qarar_execution.action_items a join qarar_meetings.meeting_assignments ma on ma.id=a.meeting_assignment_id where ma.assignment_batch_id=p_batch $$;
create function pg_temp.s104_batch_field(p_batch uuid,p_field text) returns text language sql security definer as
$$ select case p_field when 'target_count' then target_count::text when 'status' then status end from qarar_meetings.meeting_assignment_batches where id=p_batch $$;
create function pg_temp.s104_batch_minutes_lines(p_batch uuid) returns jsonb language sql security definer as
$$ select coalesce(jsonb_agg(line),'[]'::jsonb)
   from jsonb_array_elements(qarar_meetings.minutes_assignment_lines(
     'a5000000-0000-0000-0000-000000000081','a5000000-0000-0000-0000-000000000001'
   )) line where line->>'assignment_batch_id'=p_batch::text $$;
create function pg_temp.s104_batch_follow_up_tasks(p_batch uuid) returns jsonb language sql security definer as
$$ select coalesce(jsonb_agg(task),'[]'::jsonb)
   from jsonb_array_elements(api_v2.list_decision_tasks_v2('a5000000-0000-0000-0000-0000000000a1')->'tasks') task
   where task->>'assignment_batch_id'=p_batch::text $$;

create function pg_temp.s104_approve_minutes() returns void language sql security definer as
$$ set local session_replication_role=replica;
   insert into qarar_minutes.meeting_minutes(organization_id,meeting_id,status) values
   ('a5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000081','approved');
   update qarar_meetings.meetings set status='closed' where id='a5000000-0000-0000-0000-000000000081';
   set local session_replication_role=origin $$;
create function pg_temp.s104_notices(p_user uuid) returns bigint language sql security definer as
$$ select count(*) from qarar_governance.notification_outbox where payload->>'recipient_user_id'=p_user::text and event_type like 'execution.task%' $$;

select pg_temp.s104_as('a5000000-0000-0000-0000-000000000011');
select pg_temp.s104_seat_roster();
set local role authenticated;
select api_v1.open_meeting_session('a5000000-0000-0000-0000-000000000081',pg_temp.s104_meeting_token());

-- The chair issues an assignment in the session: it is confirmed, but no task is created and nobody is told.
select api_v2.propose_meeting_assignment_v2('a5000000-0000-0000-0000-000000000091','Update the study plan',null,'a5000000-0000-0000-0000-000000000013',null,current_date+30,'a5000000-0000-0000-0000-000000000012',false) ->> 'id' as held_id \gset
select is(pg_temp.s104_assignment(:'held_id'::uuid)->>'status','active','the chair''s assignment is confirmed in the session');
select is(pg_temp.s104_task(:'held_id'::uuid),'{}'::jsonb,'no execution task is created in the session');
select is(pg_temp.s104_notices('a5000000-0000-0000-0000-000000000013'),0::bigint,'the assignee is not notified in the session');
select is(pg_temp.s104_audits('meetings.assignment.held'),1::bigint,'holding the assignment is audited');
select is(api_v2.get_meeting_assignment_release_v2('a5000000-0000-0000-0000-000000000081')->>'held_count','1','the minutes page sees one held assignment');
select is(api_v2.get_meeting_assignment_release_v2('a5000000-0000-0000-0000-000000000081')->>'can_release','false','nothing can be sent before the minutes are approved');
select throws_ok($$ select api_v2.release_meeting_assignments_v2('a5000000-0000-0000-0000-000000000081') $$,'23514',null,'sending before the minutes are approved is refused');

reset role;
select pg_temp.s104_approve_minutes();
select pg_temp.s104_as('a5000000-0000-0000-0000-000000000012');
set local role authenticated;
select throws_ok($$ select api_v2.release_meeting_assignments_v2('a5000000-0000-0000-0000-000000000081') $$,'42501',null,'the rapporteur cannot send the assignments');
select is(api_v2.get_meeting_assignment_release_v2('a5000000-0000-0000-0000-000000000081')->>'can_release','false','the rapporteur is not offered the send action');

select pg_temp.s104_as('a5000000-0000-0000-0000-000000000011');
select is(api_v2.get_meeting_assignment_release_v2('a5000000-0000-0000-0000-000000000081')->>'can_release','true','the chair is offered the send action once the minutes are approved');
select is(api_v2.release_meeting_assignments_v2('a5000000-0000-0000-0000-000000000081')->>'released_count','1','the chair sends the held assignment');
select isnt(pg_temp.s104_task(:'held_id'::uuid),'{}'::jsonb,'sending creates its execution task');
select ok(pg_temp.s104_notices('a5000000-0000-0000-0000-000000000013') > 0,'the assignee is notified when it is sent');
select is(api_v2.release_meeting_assignments_v2('a5000000-0000-0000-0000-000000000081')->>'released_count','0','sending again issues nothing twice');

select * from finish();
rollback;
