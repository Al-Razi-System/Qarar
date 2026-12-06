-- The chair records a unanimous decision instead of opening the vote to the members.
-- Impact map: docs/engineering/impact/MEETING_CHAIR_UNANIMOUS_DECISION_AR.md
-- topic along its route. Decision of the product owner, 2026-10-15.
-- Impact map: docs/engineering/impact/MEETING_VOTE_EVERY_ITEM_AR.md
begin;
create extension if not exists pgtap;
select plan(37);

insert into public.organizations(id,code,name_ar) values
('83000000-0000-0000-0000-000000000001','s183','Council Vote Route');
insert into auth.users(id,email) values
('83000000-0000-0000-0000-000000000011','chair@s183.test'),
('83000000-0000-0000-0000-000000000012','rapporteur@s183.test'),
('83000000-0000-0000-0000-000000000013','member@s183.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('83000000-0000-0000-0000-000000000011','83000000-0000-0000-0000-000000000001','chair@s183.test','Council Chair'),
('83000000-0000-0000-0000-000000000012','83000000-0000-0000-0000-000000000001','rapporteur@s183.test','Council Rapporteur'),
('83000000-0000-0000-0000-000000000013','83000000-0000-0000-0000-000000000001','member@s183.test','Council Member');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('83000000-0000-0000-0000-000000000021','83000000-0000-0000-0000-000000000001','council','Council');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar,quorum_percentage) values
('83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000021','faculty','Faculty Council',60),
('83000000-0000-0000-0000-000000000023','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000021','university','University Council',60);
delete from public.roles where organization_id='83000000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('83000000-0000-0000-0000-000000000031','83000000-0000-0000-0000-000000000001','council_chair','Chair','governance_unit'),
('83000000-0000-0000-0000-000000000032','83000000-0000-0000-0000-000000000001','council_rapporteur','Rapporteur','governance_unit'),
('83000000-0000-0000-0000-000000000033','83000000-0000-0000-0000-000000000001','s183_member','Member','governance_unit');
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
select '83000000-0000-0000-0000-000000000001',v.code,split_part(v.code,'.',1),split_part(v.code,'.',2),'governance_unit',v.code
from (values ('meetings.manage'),('attendance.read'),('attendance.manage'),('quorum.read'),('quorum.manage'),
 ('voting.read'),('voting.manage'),('voting.cast'),('attendance.check_in'),('attendance.verify'),
 ('attendance.override'),('attendance.lock'),('topics.read'),('agenda.manage'),('decisions.read')) v(code)
on conflict (organization_id,code) do nothing;
-- The chair runs the meeting. Deliberately without topics.review: the
-- council's vote, not staff review authority, moves the route.
insert into public.role_permissions(organization_id,role_id,permission_id)
select '83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000031',id
from public.permissions where organization_id='83000000-0000-0000-0000-000000000001'
 and code in ('meetings.manage','attendance.read','attendance.manage','quorum.read','quorum.manage','voting.read',
  'voting.manage','voting.cast','attendance.check_in','attendance.verify','attendance.override','attendance.lock',
  'topics.read','agenda.manage','decisions.read');
insert into public.role_permissions(organization_id,role_id,permission_id)
select '83000000-0000-0000-0000-000000000001',r.role_id,p.id
from public.permissions p
cross join (values ('83000000-0000-0000-0000-000000000032'::uuid),('83000000-0000-0000-0000-000000000033'::uuid)) r(role_id)
where p.organization_id='83000000-0000-0000-0000-000000000001'
 and p.code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','topics.read','decisions.read');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('83000000-0000-0000-0000-000000000061','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000011','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000031'),
('83000000-0000-0000-0000-000000000062','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000012','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000032'),
('83000000-0000-0000-0000-000000000063','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000013','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000033'),
('83000000-0000-0000-0000-000000000064','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000011','83000000-0000-0000-0000-000000000023','83000000-0000-0000-0000-000000000031');

-- Five topics. T1-T4 follow a council route the way the route designer writes
-- it (one step per council, approved/rejected outcomes); T5 is a legacy topic.
--  T1: discussion at the faculty (approved -> university, rejected -> end), then approval at the university.
--  T2: a single approval step (approved -> complete, rejected -> reject).
--  T3: a single discussion step; its vote will tie.
--  T4: an old two-step chain whose discussion step only knows "completed" (no approved/rejected).
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('83000000-0000-0000-0000-000000000071','83000000-0000-0000-0000-000000000001','TOP-S183-1','Programme plan','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000012','approved'),
('83000000-0000-0000-0000-000000000072','83000000-0000-0000-0000-000000000001','TOP-S183-2','Budget','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000012','approved'),
('83000000-0000-0000-0000-000000000073','83000000-0000-0000-0000-000000000001','TOP-S183-3','Committee','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000012','approved'),
('83000000-0000-0000-0000-000000000074','83000000-0000-0000-0000-000000000001','TOP-S183-4','Old chain','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000012','approved'),
('83000000-0000-0000-0000-000000000075','83000000-0000-0000-0000-000000000001','TOP-S183-5','Legacy item','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000012','approved');

set local session_replication_role=replica;
insert into qarar_governance.workflow_templates(id,organization_id,code,name_ar,created_by_user_id)
select ('83000000-0000-0000-0000-0000000001a'||n)::uuid,'83000000-0000-0000-0000-000000000001','s183_route_'||n,'Route '||n,'83000000-0000-0000-0000-000000000011'
from generate_series(1,4) n;
insert into qarar_governance.workflow_template_versions(id,organization_id,workflow_template_id,version_no,status,validation_status,created_by_user_id,activated_by_user_id,activated_at)
select ('83000000-0000-0000-0000-0000000001b'||n)::uuid,'83000000-0000-0000-0000-000000000001',('83000000-0000-0000-0000-0000000001a'||n)::uuid,1,'active','valid','83000000-0000-0000-0000-000000000011','83000000-0000-0000-0000-000000000011',now()
from generate_series(1,4) n;
-- Template steps: c<topic><step>.
insert into qarar_governance.workflow_template_steps(id,organization_id,workflow_template_version_id,step_code,name_ar,sequence_no,step_type,responsibility,governance_unit_id,is_initial,is_terminal,allowed_outcomes) values
('83000000-0000-0000-0000-0000000001c1','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b1','faculty','مناقشة مجلس الكلية',1,'discussion','discuss','83000000-0000-0000-0000-000000000022',true,false,array['approved','rejected']),
('83000000-0000-0000-0000-0000000001c2','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b1','university','اعتماد مجلس الجامعة',2,'approval','final_approve','83000000-0000-0000-0000-000000000023',false,true,array['approved','rejected']),
('83000000-0000-0000-0000-0000000001c3','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b2','approve','اعتماد مجلس الكلية',1,'approval','final_approve','83000000-0000-0000-0000-000000000022',true,true,array['approved','rejected']),
('83000000-0000-0000-0000-0000000001c4','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b3','discuss','مناقشة مجلس الكلية',1,'discussion','discuss','83000000-0000-0000-0000-000000000022',true,true,array['approved','rejected']),
('83000000-0000-0000-0000-0000000001c5','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b4','discuss','عرض ومناقشة',1,'discussion','discuss','83000000-0000-0000-0000-000000000022',true,false,array['completed']),
('83000000-0000-0000-0000-0000000001c6','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b4','vote','تصويت المجلس',2,'voting','final_approve','83000000-0000-0000-0000-000000000022',false,true,array['approved','rejected','tie','no_vote']);
insert into qarar_governance.workflow_template_transitions(organization_id,workflow_template_version_id,from_step_id,to_step_id,outcome_code,transition_type) values
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b1','83000000-0000-0000-0000-0000000001c1','83000000-0000-0000-0000-0000000001c2','approved','forward'),
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b1','83000000-0000-0000-0000-0000000001c1',null,'rejected','reject'),
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b1','83000000-0000-0000-0000-0000000001c2',null,'approved','complete'),
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b1','83000000-0000-0000-0000-0000000001c2',null,'rejected','reject'),
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b2','83000000-0000-0000-0000-0000000001c3',null,'approved','complete'),
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b2','83000000-0000-0000-0000-0000000001c3',null,'rejected','reject'),
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b3','83000000-0000-0000-0000-0000000001c4',null,'approved','complete'),
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b3','83000000-0000-0000-0000-0000000001c4',null,'rejected','reject'),
('83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001b4','83000000-0000-0000-0000-0000000001c5','83000000-0000-0000-0000-0000000001c6','completed','forward');
-- Each route hangs on its topic's governance mapping (an existing routing decision).
insert into qarar_governance.topic_governance_mappings(id,organization_id,topic_id,governance_source,routing_status,routing_decision_id,workflow_template_version_id,snapshot,mapped_by_user_id)
select ('83000000-0000-0000-0000-0000000001d'||n)::uuid,'83000000-0000-0000-0000-000000000001',('83000000-0000-0000-0000-00000000007'||n)::uuid,
 'regulated','routing_ready',gen_random_uuid(),('83000000-0000-0000-0000-0000000001b'||n)::uuid,'{}','83000000-0000-0000-0000-000000000011'
from generate_series(1,4) n;
insert into qarar_governance.workflow_instances(id,organization_id,topic_id,topic_governance_mapping_id,workflow_template_version_id,status,started_by_user_id,snapshot)
select ('83000000-0000-0000-0000-0000000001e'||n)::uuid,'83000000-0000-0000-0000-000000000001',('83000000-0000-0000-0000-00000000007'||n)::uuid,
 ('83000000-0000-0000-0000-0000000001d'||n)::uuid,('83000000-0000-0000-0000-0000000001b'||n)::uuid,'active','83000000-0000-0000-0000-000000000011','{}'
from generate_series(1,4) n;
-- Instance steps: f<template step>; the first step of each route is active.
insert into qarar_governance.workflow_instance_steps(id,organization_id,workflow_instance_id,template_step_id,sequence_no,status,assigned_unit_id,opened_at,snapshot) values
('83000000-0000-0000-0000-0000000001f1','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001e1','83000000-0000-0000-0000-0000000001c1',1,'active','83000000-0000-0000-0000-000000000022',now(),'{"responsibility":"discuss"}'),
('83000000-0000-0000-0000-0000000001f2','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001e1','83000000-0000-0000-0000-0000000001c2',2,'pending','83000000-0000-0000-0000-000000000023',null,'{"responsibility":"final_approve"}'),
('83000000-0000-0000-0000-0000000001f3','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001e2','83000000-0000-0000-0000-0000000001c3',1,'active','83000000-0000-0000-0000-000000000022',now(),'{"responsibility":"final_approve"}'),
('83000000-0000-0000-0000-0000000001f4','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001e3','83000000-0000-0000-0000-0000000001c4',1,'active','83000000-0000-0000-0000-000000000022',now(),'{"responsibility":"discuss"}'),
('83000000-0000-0000-0000-0000000001f5','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001e4','83000000-0000-0000-0000-0000000001c5',1,'active','83000000-0000-0000-0000-000000000022',now(),'{"responsibility":"discuss"}'),
('83000000-0000-0000-0000-0000000001f6','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-0000000001e4','83000000-0000-0000-0000-0000000001c6',2,'pending','83000000-0000-0000-0000-000000000022',null,'{"responsibility":"final_approve"}');
update qarar_governance.workflow_instances i set current_step_id=s.id
from qarar_governance.workflow_instance_steps s
where s.workflow_instance_id=i.id and s.status='active' and i.organization_id='83000000-0000-0000-0000-000000000001';
update qarar_topics.topics t set governance_source='regulated',routing_status='routing_ready',
 workflow_instance_id=i.id,current_workflow_step_id=i.current_step_id,workflow_template_version_id=i.workflow_template_version_id
from qarar_governance.workflow_instances i
where i.topic_id=t.id and t.organization_id='83000000-0000-0000-0000-000000000001';
set local session_replication_role=origin;

insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('83000000-0000-0000-0000-000000000081','83000000-0000-0000-0000-000000000001','MTG-S183-1','83000000-0000-0000-0000-000000000022','Faculty Council Meeting',current_date,'83000000-0000-0000-0000-000000000011','ready_to_start'),
('83000000-0000-0000-0000-000000000082','83000000-0000-0000-0000-000000000001','MTG-S183-2','83000000-0000-0000-0000-000000000023','University Council Draft',current_date + 1,'83000000-0000-0000-0000-000000000011','draft'),
('83000000-0000-0000-0000-000000000083','83000000-0000-0000-0000-000000000001','MTG-S183-3','83000000-0000-0000-0000-000000000022','Faculty Council Draft',current_date + 1,'83000000-0000-0000-0000-000000000011','draft');
insert into public.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order)
select ('83000000-0000-0000-0000-00000000009'||n)::uuid,'83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000081',
 ('83000000-0000-0000-0000-00000000007'||n)::uuid,n
from generate_series(1,5) n;

create temporary table s183_state(round_id uuid, result jsonb);
insert into s183_state default values;
grant select,insert,update,delete on s183_state to authenticated;

create function pg_temp.s183_item(p_order integer) returns jsonb language sql as
$$ select i from jsonb_array_elements(api_v1.get_meeting_detail('83000000-0000-0000-0000-000000000081')->'agenda_items') i
   where (i->>'agenda_order')::integer=p_order $$;
create function pg_temp.s183_meeting_token() returns timestamptz language sql security definer as
$$ select updated_at from qarar_meetings.meetings where id='83000000-0000-0000-0000-000000000081' $$;
create function pg_temp.s183_item_token(p_order integer) returns timestamptz language sql security definer as
$$ select updated_at from qarar_meetings.agenda_items where id=('83000000-0000-0000-0000-00000000009'||p_order)::uuid $$;
create function pg_temp.s183_step(p_id uuid) returns qarar_governance.workflow_instance_steps language sql security definer as
$$ select * from qarar_governance.workflow_instance_steps where id=p_id $$;
create function pg_temp.s183_topic(p_id uuid) returns qarar_topics.topics language sql security definer as
$$ select * from qarar_topics.topics where id=p_id $$;
-- The whole test is one transaction, so updated_at (now()) predates closed_at
-- (clock_timestamp()); align the rounds so the final-summary guard compares like with like.
create function pg_temp.s183_align_round_clock() returns void language sql security definer as
$$ update qarar_voting.voting_rounds set closed_at=now() where meeting_id='83000000-0000-0000-0000-000000000081' and status='closed' $$;
create function pg_temp.s183_round() returns qarar_voting.voting_rounds language sql security definer as
$$ select * from qarar_voting.voting_rounds where id=(select round_id from s183_state) $$;
-- Discuss an item, then open its vote; returns nothing, keeps the round id.
create function pg_temp.s183_discuss_and_open(p_order integer) returns void language plpgsql as $$
begin
  perform api_v1.update_agenda_discussion(('83000000-0000-0000-0000-00000000009'||p_order)::uuid,'under_discussion',null,pg_temp.s183_item_token(p_order));
  perform api_v1.update_agenda_discussion(('83000000-0000-0000-0000-00000000009'||p_order)::uuid,'discussed',null,pg_temp.s183_item_token(p_order));
  update s183_state set round_id=(api_v1.open_voting_round(('83000000-0000-0000-0000-00000000009'||p_order)::uuid,pg_temp.s183_meeting_token())->>'voting_round_id')::uuid;
end $$;
create function pg_temp.s183_vote(p_user text, p_value text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',json_build_object('sub',p_user,'role','authenticated')::text,true);
  perform api_v1.cast_vote((select round_id from s183_state),p_value,null);
end $$;
create function pg_temp.s183_as(p_user text) returns void language sql as
$$ select set_config('request.jwt.claims',json_build_object('sub',p_user,'role','authenticated')::text,true)::text; select null::void $$;

-- Extra people: a chair of the OTHER council only, a manager with the same permissions as the chair
-- but no chair role, and a system administrator without any membership.
insert into auth.users(id,email) values
('83000000-0000-0000-0000-000000000014','otherchair@s183.test'),
('83000000-0000-0000-0000-000000000015','manager@s183.test'),
('83000000-0000-0000-0000-000000000016','sysadmin@s183.test');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('83000000-0000-0000-0000-000000000014','83000000-0000-0000-0000-000000000001','otherchair@s183.test','Other Chair',false),
('83000000-0000-0000-0000-000000000015','83000000-0000-0000-0000-000000000001','manager@s183.test','Manager',false),
('83000000-0000-0000-0000-000000000016','83000000-0000-0000-0000-000000000001','sysadmin@s183.test','System Admin',true);
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('83000000-0000-0000-0000-000000000034','83000000-0000-0000-0000-000000000001','s183_manager','Manager','governance_unit');
insert into public.role_permissions(organization_id,role_id,permission_id)
select '83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000034',id
from public.permissions where organization_id='83000000-0000-0000-0000-000000000001'
 and code in ('meetings.manage','voting.manage','voting.cast','agenda.manage','voting.read','attendance.read','quorum.read','topics.read','decisions.read');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar,quorum_percentage) values
('83000000-0000-0000-0000-000000000024','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000021','science','Science Council',60);
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('83000000-0000-0000-0000-000000000065','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000014','83000000-0000-0000-0000-000000000024','83000000-0000-0000-0000-000000000031'),
('83000000-0000-0000-0000-000000000066','83000000-0000-0000-0000-000000000001','83000000-0000-0000-0000-000000000015','83000000-0000-0000-0000-000000000022','83000000-0000-0000-0000-000000000034');
create function pg_temp.s183_discuss(p_order integer) returns void language plpgsql as $$
begin
  perform api_v1.update_agenda_discussion(('83000000-0000-0000-0000-00000000009'||p_order)::uuid,'under_discussion',null,pg_temp.s183_item_token(p_order));
  perform api_v1.update_agenda_discussion(('83000000-0000-0000-0000-00000000009'||p_order)::uuid,'discussed',null,pg_temp.s183_item_token(p_order));
end $$;
create function pg_temp.s183_save_result(p_sql text) returns void language plpgsql as $$
declare v jsonb;
begin
  execute 'select ('||substr(p_sql,8)||')' into v;
  update s183_state set result=v, round_id=(v->>'voting_round_id')::uuid;
end $$;

create function pg_temp.s183_audit_count(p_action text) returns integer language sql security definer as
$$ select count(*)::integer from qarar_audit.audit_logs where action=p_action and entity_id=(select round_id from s183_state) $$;

create function pg_temp.s183_registry(p_version text, p_name text) returns integer language sql security definer as
$$ select count(*)::integer from qarar_architecture.api_contract_registry where api_version=p_version and (p_name is null or contract_name=p_name) $$;

set local role authenticated;
select pg_temp.s183_as('83000000-0000-0000-0000-000000000011');
select api_v1.open_meeting_session('83000000-0000-0000-0000-000000000081',pg_temp.s183_meeting_token());
select api_v1.verify_attendance(ar.id,'present','Verified in the room',ar.updated_at)
from public.attendance_records ar where ar.meeting_id='83000000-0000-0000-0000-000000000081';
select api_v1.recalculate_meeting_quorum('83000000-0000-0000-0000-000000000081',true);

-- 1. Discussion (and so any consensus) needs the locked roster; the item is discussed first.
select api_v1.lock_attendance_roster('83000000-0000-0000-0000-000000000081',pg_temp.s183_meeting_token());
select pg_temp.s183_discuss(1);

-- 2. Only the council's chair. Everyone else is refused in the meeting's own context.
select pg_temp.s183_as('83000000-0000-0000-0000-000000000012');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '42501',null,'the rapporteur cannot record a consensus');
select pg_temp.s183_as('83000000-0000-0000-0000-000000000013');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '42501',null,'a member cannot record a consensus');
select pg_temp.s183_as('83000000-0000-0000-0000-000000000014');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '42501',null,'the chair of another council cannot record a consensus here');
select pg_temp.s183_as('83000000-0000-0000-0000-000000000015');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '42501',null,'the same permissions without the chair role are not enough');
select pg_temp.s183_as('83000000-0000-0000-0000-000000000016');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '42501',null,'a system administrator is not the council chair');
select is((select count(*) from qarar_voting.voting_rounds where meeting_id='83000000-0000-0000-0000-000000000081'),0::bigint,'refused attempts leave no round behind');

-- 3. The chair: input and state checks.
select pg_temp.s183_as('83000000-0000-0000-0000-000000000011');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','no',pg_temp.s183_meeting_token())$$,
 '22023',null,'a consensus needs a written reason');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','Every member present agreed.',pg_temp.s183_meeting_token() - interval '1 minute')$$,
 'PT409',null,'a stale meeting token is a conflict');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000092','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '23514',null,'an item whose discussion has not ended cannot be settled by consensus');

select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','abstained','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '22023',null,'the outcome must be approval or rejection');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091',null,'Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '22023',null,'a missing outcome is refused');

-- 4. The chair records the consensus on item 1 (route: faculty discussion, then university approval).
select pg_temp.s183_save_result($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$);
select is((select result->>'status' from s183_state),'closed','the consensus closes the round at once');
select is((pg_temp.s183_round()).resolution_method,'chair_unanimous','the round records how it was decided');
select is((pg_temp.s183_round()).result,'approved','the consensus approves the item');
select is((pg_temp.s183_round()).unanimity_declared_by_user_id,'83000000-0000-0000-0000-000000000011'::uuid,'the declaration carries the chair''s name');
select is((pg_temp.s183_round()).unanimity_reason,'Every member present agreed.','the declaration carries the reason');
select is((pg_temp.s183_round()).unanimity_present_count,(select count(*)::integer from qarar_attendance.attendance_records where meeting_id='83000000-0000-0000-0000-000000000081' and attendance_status in('present','late')),'the declaration freezes how many were present');
select ok((pg_temp.s183_round()).approve_count is null and (pg_temp.s183_round()).reject_count is null and (pg_temp.s183_round()).abstain_count is null,'no counts are invented for members');
select is((select count(*) from qarar_voting.votes where voting_round_id=(select round_id from s183_state)),0::bigint,'no votes are recorded in the members'' names');
select is((select count(*) from qarar_voting.voting_eligible_members where voting_round_id=(select round_id from s183_state)),0::bigint,'no member is counted as an eligible voter');
select is((select voting_status||'/'||voting_result from qarar_meetings.agenda_items where id='83000000-0000-0000-0000-000000000091'),'closed/approved','the agenda item shows the closed approved vote');
select is((pg_temp.s183_step('83000000-0000-0000-0000-0000000001f1')).outcome_code,'approved','the council step closes with the approved outcome');
select is((pg_temp.s183_step('83000000-0000-0000-0000-0000000001f2')).status,'active','the next council step opens');
select is(pg_temp.s183_audit_count('voting.unanimous_declared'),1,'the declaration is audited');
select is(
 (select r->>'resolution_method' from jsonb_array_elements(api_v1.list_meeting_voting_rounds('83000000-0000-0000-0000-000000000081')) r where r->>'id'=(select round_id::text from s183_state)),
 'chair_unanimous','the room snapshot says the round was a consensus');
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000091','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '23514',null,'a settled item cannot be settled again');
select lives_ok($$select api_v1.create_decision_from_voting_round((select round_id from s183_state),'The council unanimously approves the programme plan.',true)$$,
 'the decision is drafted from the consensus like from any approved round');

-- 5. A member vote on another item is untouched, and blocks a consensus while open.
select pg_temp.s183_discuss(2);
update s183_state set round_id=(api_v1.open_voting_round('83000000-0000-0000-0000-000000000092',pg_temp.s183_meeting_token())->>'voting_round_id')::uuid;
select pg_temp.s183_discuss(3);
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000093','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '23514',null,'a consensus cannot be recorded while a vote is open in the meeting');
select pg_temp.s183_vote('83000000-0000-0000-0000-000000000011','approve');
select pg_temp.s183_vote('83000000-0000-0000-0000-000000000012','approve');
select pg_temp.s183_vote('83000000-0000-0000-0000-000000000013','approve');
select pg_temp.s183_vote('83000000-0000-0000-0000-000000000015','approve');
select pg_temp.s183_as('83000000-0000-0000-0000-000000000011');
select api_v1.close_voting_round((select round_id from s183_state),null);
select is((pg_temp.s183_round()).resolution_method,'member_vote','a members'' vote keeps its method');
select ok((pg_temp.s183_round()).unanimity_declared_by_user_id is null and (pg_temp.s183_round()).unanimity_reason is null,'a members'' vote carries no consensus fields');
select is((pg_temp.s183_round()).approve_count,4,'its counts are real');

-- 6. Route rules still apply: a step that cannot be voted on cannot be settled by consensus either.
select pg_temp.s183_discuss(4);
select throws_ok($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000094','approved','Every member present agreed.',pg_temp.s183_meeting_token())$$,
 '55000',null,'the route''s own vote rules apply to a consensus');

-- 7. A legacy topic without a route can be settled by consensus.
select pg_temp.s183_discuss(5);
select pg_temp.s183_save_result($$select api_v2.declare_unanimous_decision_v2('83000000-0000-0000-0000-000000000095','rejected','Every member present rejected it.',pg_temp.s183_meeting_token())$$);
select is((select result->>'result' from s183_state),'rejected','a legacy topic can be settled by a unanimous rejection');
select is((select resolution_method||'/'||result||'/'||status from qarar_voting.voting_rounds where id=(select (result->>'voting_round_id')::uuid from s183_state)),'chair_unanimous/rejected/closed','the rejection is stored as a closed consensus round');
select is((select voting_status||'/'||voting_result from qarar_meetings.agenda_items where id='83000000-0000-0000-0000-000000000095'),'closed/rejected','the agenda item shows the rejection');

-- 8. The API contract is registered and callable only by signed-in users.
select is(pg_temp.s183_registry('v2','declare_unanimous_decision_v2'),1,'the contract is registered in api_v2');
select is(pg_temp.s183_registry('v1',null),251,'api_v1 stays frozen');

select * from finish();
rollback;
