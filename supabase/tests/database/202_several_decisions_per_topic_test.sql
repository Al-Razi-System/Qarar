-- One vote per topic, then several numbered decisions under it, each with its own assignments (owner, 28 December 2026).
-- Impact map: docs/engineering/impact/SEVERAL_DECISIONS_PER_TOPIC_20261228_AR.md
begin;
create extension if not exists pgtap;
select plan(55);

insert into public.organizations(id,code,name_ar) values
('c2020000-0000-0000-0000-000000000001','s202-prod','Several Decisions'),
('c2020000-0000-0000-0000-000000000002','s202-foreign','Other Tenant');
insert into auth.users(id,email) values
('c2020000-0000-0000-0000-000000000011','chair@s202.test'),
('c2020000-0000-0000-0000-000000000012','rapporteur@s202.test'),
('c2020000-0000-0000-0000-000000000013','member@s202.test'),
('c2020000-0000-0000-0000-000000000014','foreign@s202.test'),
('c2020000-0000-0000-0000-000000000015','sysadmin@s202.test'),
('c2020000-0000-0000-0000-000000000016','secretary@s202.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('c2020000-0000-0000-0000-000000000011','c2020000-0000-0000-0000-000000000001','chair@s202.test','Council Chair'),
('c2020000-0000-0000-0000-000000000012','c2020000-0000-0000-0000-000000000001','rapporteur@s202.test','Council Rapporteur'),
('c2020000-0000-0000-0000-000000000013','c2020000-0000-0000-0000-000000000001','member@s202.test','Council Member'),
('c2020000-0000-0000-0000-000000000014','c2020000-0000-0000-0000-000000000002','foreign@s202.test','Foreign'),
('c2020000-0000-0000-0000-000000000016','c2020000-0000-0000-0000-000000000001','secretary@s202.test','Council Secretary');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('c2020000-0000-0000-0000-000000000015','c2020000-0000-0000-0000-000000000001','sysadmin@s202.test','System Admin',true);
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('c2020000-0000-0000-0000-000000000021','c2020000-0000-0000-0000-000000000001','council','Council');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar,quorum_percentage) values
('c2020000-0000-0000-0000-000000000022','c2020000-0000-0000-0000-000000000001',
 'c2020000-0000-0000-0000-000000000021','main','Main Council',60);
update qarar_core.governance_units set minute_approval_rule='all_present_members'
where id='c2020000-0000-0000-0000-000000000022';
-- Organizations are seeded with empty council leadership roles; use fixed ids instead.
delete from public.roles where organization_id='c2020000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('c2020000-0000-0000-0000-000000000031','c2020000-0000-0000-0000-000000000001','council_chair','Chair','governance_unit'),
('c2020000-0000-0000-0000-000000000032','c2020000-0000-0000-0000-000000000001','council_rapporteur','Rapporteur','governance_unit'),
('c2020000-0000-0000-0000-000000000033','c2020000-0000-0000-0000-000000000001','s202_member','Member','governance_unit'),
('c2020000-0000-0000-0000-000000000034','c2020000-0000-0000-0000-000000000001','s202_secretary','Secretary','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('c2020000-0000-0000-0000-000000000041','c2020000-0000-0000-0000-000000000001','meetings.manage','meetings','manage','governance_unit','Manage meeting'),
('c2020000-0000-0000-0000-000000000042','c2020000-0000-0000-0000-000000000001','attendance.read','attendance','read','governance_unit','Read attendance'),
('c2020000-0000-0000-0000-000000000043','c2020000-0000-0000-0000-000000000001','attendance.manage','attendance','manage','governance_unit','Manage attendance'),
('c2020000-0000-0000-0000-000000000044','c2020000-0000-0000-0000-000000000001','quorum.read','quorum','read','governance_unit','Read quorum'),
('c2020000-0000-0000-0000-000000000045','c2020000-0000-0000-0000-000000000001','quorum.manage','quorum','manage','governance_unit','Manage quorum'),
('c2020000-0000-0000-0000-000000000046','c2020000-0000-0000-0000-000000000001','voting.read','voting','read','governance_unit','Read voting'),
('c2020000-0000-0000-0000-000000000047','c2020000-0000-0000-0000-000000000001','voting.manage','voting','manage','governance_unit','Manage voting'),
('c2020000-0000-0000-0000-000000000048','c2020000-0000-0000-0000-000000000001','voting.cast','voting','cast','governance_unit','Cast vote'),
('c2020000-0000-0000-0000-000000000049','c2020000-0000-0000-0000-000000000001','attendance.check_in','attendance','check_in','governance_unit','Self check-in'),
('c2020000-0000-0000-0000-000000000050','c2020000-0000-0000-0000-000000000001','attendance.verify','attendance','verify','governance_unit','Verify attendance'),
('c2020000-0000-0000-0000-000000000051','c2020000-0000-0000-0000-000000000001','attendance.override','attendance','override','governance_unit','Override attendance'),
('c2020000-0000-0000-0000-000000000052','c2020000-0000-0000-0000-000000000001','attendance.lock','attendance','lock','governance_unit','Lock attendance'),
('c2020000-0000-0000-0000-000000000053','c2020000-0000-0000-0000-000000000001','topics.read','topics','read','governance_unit','Read governed topics'),
('c2020000-0000-0000-0000-000000000054','c2020000-0000-0000-0000-000000000001','agenda.manage','agenda','manage','governance_unit','Manage agenda'),
('c2020000-0000-0000-0000-000000000055','c2020000-0000-0000-0000-000000000001','decisions.read','decisions','read','governance_unit','Read decisions')
on conflict (organization_id,code) do nothing;
-- The chair, and an administrative secretary who is not council leadership,
-- hold every permission of the council.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'c2020000-0000-0000-0000-000000000001',role_id,p.id
from public.permissions p
cross join (values ('c2020000-0000-0000-0000-000000000031'::uuid),('c2020000-0000-0000-0000-000000000034'::uuid)) r(role_id)
where p.organization_id='c2020000-0000-0000-0000-000000000001'
  and p.code in ('meetings.manage','attendance.read','attendance.manage','quorum.read','quorum.manage','voting.read','voting.manage','voting.cast','attendance.check_in','attendance.verify','attendance.override','attendance.lock','topics.read','agenda.manage','decisions.read');
-- The rapporteur is contextual council leadership without a copied agenda permission.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000032',id
from public.permissions where organization_id='c2020000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','topics.read','decisions.read');
-- A member reads decisions and votes, nothing more.
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000033',id
from public.permissions where organization_id='c2020000-0000-0000-0000-000000000001' and code in ('attendance.read','quorum.read','voting.read','voting.cast','attendance.check_in','decisions.read');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('c2020000-0000-0000-0000-000000000061','c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000011','c2020000-0000-0000-0000-000000000022','c2020000-0000-0000-0000-000000000031'),
('c2020000-0000-0000-0000-000000000062','c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000012','c2020000-0000-0000-0000-000000000022','c2020000-0000-0000-0000-000000000032'),
('c2020000-0000-0000-0000-000000000063','c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000013','c2020000-0000-0000-0000-000000000022','c2020000-0000-0000-0000-000000000033');
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('c2020000-0000-0000-0000-000000000071','c2020000-0000-0000-0000-000000000001','TOP-S202','Decision Topic',
 'c2020000-0000-0000-0000-000000000022','c2020000-0000-0000-0000-000000000011','approved');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('c2020000-0000-0000-0000-000000000081','c2020000-0000-0000-0000-000000000001','MTG-S202-1','c2020000-0000-0000-0000-000000000022','Decision Meeting',current_date,'c2020000-0000-0000-0000-000000000011','ready_to_start');
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('c2020000-0000-0000-0000-000000000072','c2020000-0000-0000-0000-000000000001','TOP-S202-2','Report Topic',
 'c2020000-0000-0000-0000-000000000022','c2020000-0000-0000-0000-000000000011','approved'),
('c2020000-0000-0000-0000-000000000073','c2020000-0000-0000-0000-000000000001','TOP-S202-3','Second Report',
 'c2020000-0000-0000-0000-000000000022','c2020000-0000-0000-0000-000000000011','approved');
insert into public.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('c2020000-0000-0000-0000-000000000091','c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000081','c2020000-0000-0000-0000-000000000071',1),
('c2020000-0000-0000-0000-000000000092','c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000081','c2020000-0000-0000-0000-000000000072',2),
('c2020000-0000-0000-0000-000000000093','c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000081','c2020000-0000-0000-0000-000000000073',3);
update qarar_topics.topics set governance_source='custom',meeting_scope_id='c2020000-0000-0000-0000-000000000081' where id in ('c2020000-0000-0000-0000-000000000072','c2020000-0000-0000-0000-000000000073');
update qarar_meetings.agenda_items set requires_voting=false where id in ('c2020000-0000-0000-0000-000000000092','c2020000-0000-0000-0000-000000000093');

create temporary table s202_state(round_id uuid, first_id uuid, second_id uuid, third_id uuid, draft text, topic jsonb);
insert into s202_state default values;
grant select,insert,update,delete on s202_state to authenticated;
create function pg_temp.s202_as(p_n text) returns void language sql as
$$ select set_config('request.jwt.claims',json_build_object('sub','c2020000-0000-0000-0000-0000000000'||p_n,'role','authenticated')::text,true); select null::void $$;
create function pg_temp.s202_id(p_n text) returns uuid language sql immutable as $$ select ('c2020000-0000-0000-0000-0000000000'||p_n)::uuid $$;
create function pg_temp.s202_meeting_token() returns timestamptz language sql security definer as $$ select updated_at from qarar_meetings.meetings where id=pg_temp.s202_id('81') $$;
create function pg_temp.s202_item_token(p_n text) returns timestamptz language sql security definer as $$ select updated_at from qarar_meetings.agenda_items where id=pg_temp.s202_id(p_n) $$;
create function pg_temp.s202_token(p_id uuid) returns timestamptz language sql security definer as $$ select updated_at from qarar_decisions.decisions where id=p_id $$;
create function pg_temp.s202_list(p_n text) returns text language sql security definer as
$$ select string_agg(item_order||':'||decision_text,' / ' order by item_order) from qarar_decisions.decisions where agenda_item_id=pg_temp.s202_id(p_n) $$;
create function pg_temp.s202_topic() returns jsonb language sql security definer as
$$ select jsonb_build_object('topic',to_jsonb(t),'history',(select count(*) from qarar_topics.topic_status_history h where h.topic_id=t.id)) from qarar_topics.topics t where id=pg_temp.s202_id('71') $$;
create function pg_temp.s202_assign(p_decision uuid, p_title text, p_request text) returns jsonb language sql as
$$ select api_v2.propose_decision_assignment_batch_v2(p_decision,p_title,null,jsonb_build_array(jsonb_build_object('kind','user','id',pg_temp.s202_id('13'))),null,null,false,pg_temp.s202_id(p_request)) $$;

set local role authenticated;
select pg_temp.s202_as('11');
select api_v1.open_meeting_session(pg_temp.s202_id('81'),pg_temp.s202_meeting_token());
select api_v1.verify_attendance(ar.id,case when ar.user_id=pg_temp.s202_id('13') then 'absent' else 'present' end,'Verified in the room',ar.updated_at)
from public.attendance_records ar where ar.meeting_id=pg_temp.s202_id('81');
select api_v1.recalculate_meeting_quorum(pg_temp.s202_id('81'),true);
select api_v1.lock_attendance_roster(pg_temp.s202_id('81'),pg_temp.s202_meeting_token());
select api_v1.apply_quorum_failure(pg_temp.s202_id('81'),'continue','استكمال الاختبار بقرار الرئيس',pg_temp.s202_meeting_token())
where (api_v1.get_meeting_session_detail(pg_temp.s202_id('81'))->'quorum'->>'quorum_status')<>'met';
select api_v1.update_agenda_discussion(pg_temp.s202_id('91'),'under_discussion','افتتاح المناقشة',pg_temp.s202_item_token('91'));
select api_v1.update_agenda_discussion(pg_temp.s202_id('91'),'discussed','ملخص المناقشة قبل التصويت',pg_temp.s202_item_token('91'));
update s202_state set round_id=(api_v1.open_voting_round(pg_temp.s202_id('91'),pg_temp.s202_meeting_token())->>'voting_round_id')::uuid;
select api_v1.cast_vote((select round_id from s202_state),'approve',null);
select pg_temp.s202_as('12');
select api_v1.cast_vote((select round_id from s202_state),'approve',null);
select pg_temp.s202_as('11');
select api_v1.close_voting_round((select round_id from s202_state),'اكتمل تصويت الحاضرين');

-- The first decision, as before.
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'قرار سابق لأوانه على البند.',pg_temp.s202_id('a0'))$$,'55000',null,'no further decision before the first one');
update s202_state set first_id=(api_v1.create_decision_from_voting_round((select round_id from s202_state),'اعتماد الخطة كما عُرضت.',true)->>'id')::uuid;
update s202_state set topic=pg_temp.s202_topic();

-- Adding.
select pg_temp.s202_as('13');
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'إضافة من عضو غير مخول.',pg_temp.s202_id('a1'))$$,'42501',null,'an ordinary member cannot add a decision');
select pg_temp.s202_as('15');
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'إضافة من مسؤول النظام.',pg_temp.s202_id('a1'))$$,'42501',null,'nor a system administrator');
select pg_temp.s202_as('14');
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'إضافة من جهة أخرى.',pg_temp.s202_id('a1'))$$,'P0002',null,'another organisation does not see the item');
select pg_temp.s202_as('12');
update s202_state set second_id=(api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'تكليف اللجنة المالية بإعداد الموازنة.',pg_temp.s202_id('a1'))->>'id')::uuid;
select is(pg_temp.s202_list('91'),'1:اعتماد الخطة كما عُرضت. / 2:تكليف اللجنة المالية بإعداد الموازنة.','the rapporteur adds a second decision after the first');
select is((select outcome_kind||'|'||decision_status from qarar_decisions.decisions where id=(select second_id from s202_state)),'approval|ready_for_approval','it carries the outcome of the vote and waits for the minutes');
select is(api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'تكليف اللجنة المالية بإعداد الموازنة.',pg_temp.s202_id('a1'))->>'id',(select second_id::text from s202_state),'repeating the request returns the same decision');
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'نص مختلف بالطلب نفسه.',pg_temp.s202_id('a1'))$$,'23505',null,'the same request with another text is refused, never dropped silently');
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),' اعتماد الخطة كما عُرضت. ',pg_temp.s202_id('a2'))$$,'23505',null,'the same text is not decided twice on one topic');
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'قصير',pg_temp.s202_id('a2'))$$,'22023',null,'a decision needs ten characters');
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'قرار بلا معرّف طلب.',null)$$,'22023',null,'a request identifier is required');
select pg_temp.s202_as('11');
update s202_state set third_id=(api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'رفع تقرير ربعي إلى المجلس.',pg_temp.s202_id('a3'))->>'id')::uuid;
select is((select count(distinct decision_no)::int from qarar_decisions.decisions where agenda_item_id=pg_temp.s202_id('91')),3,'the chair adds a third; each has its own number');
select is(api_v1.create_decision_from_voting_round((select round_id from s202_state),'محاولة ثانية من شاشة قديمة.',true)->>'id',(select first_id::text from s202_state),'the first-decision contract still answers with the first decision');
select is(pg_temp.s202_topic(),(select topic from s202_state),'further decisions never move the topic or its route');

-- Ordering.
select throws_ok($$select api_v2.reorder_agenda_item_decisions_v2(pg_temp.s202_id('91'),array[(select first_id from s202_state),(select second_id from s202_state)])$$,'PT409',null,'an order that misses a decision is stale');
select throws_ok($$select api_v2.reorder_agenda_item_decisions_v2(pg_temp.s202_id('91'),array[(select first_id from s202_state),(select first_id from s202_state),(select second_id from s202_state)])$$,'PT409',null,'an order that repeats a decision is refused');
select lives_ok($$select api_v2.reorder_agenda_item_decisions_v2(pg_temp.s202_id('91'),array[(select first_id from s202_state),(select third_id from s202_state),(select second_id from s202_state)])$$,'the chair reorders');
select is(pg_temp.s202_list('91'),'1:اعتماد الخطة كما عُرضت. / 2:رفع تقرير ربعي إلى المجلس. / 3:تكليف اللجنة المالية بإعداد الموازنة.','the new order is kept');
select is((select string_agg(row->>'id',',' order by ord) from jsonb_array_elements(api_v1.list_meeting_decisions(pg_temp.s202_id('81'))) with ordinality r(row,ord)),
 (select concat_ws(',',first_id,third_id,second_id) from s202_state),'the room lists them in that order');
select pg_temp.s202_as('13');
select throws_ok($$select api_v2.reorder_agenda_item_decisions_v2(pg_temp.s202_id('91'),array[(select first_id from s202_state),(select second_id from s202_state),(select third_id from s202_state)])$$,'42501',null,'a member cannot reorder');
select is((select bool_or((row->>'can_remove')::boolean or (row->>'can_arrange')::boolean) from jsonb_array_elements(api_v1.list_meeting_decisions(pg_temp.s202_id('81'))) row),false,'and is offered none of it');

-- Assignments on a chosen decision.
select throws_ok($$select pg_temp.s202_assign((select second_id from s202_state),'إعداد الموازنة التقديرية','b1')$$,'42501',null,'a member cannot assign');
select pg_temp.s202_as('12');
select is(pg_temp.s202_assign((select second_id from s202_state),'إعداد الموازنة التقديرية','b1')->>'decision_id',(select second_id::text from s202_state),'the rapporteur assigns on the chosen decision');
select is(pg_temp.s202_assign((select second_id from s202_state),'إعداد الموازنة التقديرية','b1')->>'decision_id',(select second_id::text from s202_state),'repeating it is safe');
select throws_ok($$select pg_temp.s202_assign((select first_id from s202_state),'إعداد الموازنة التقديرية','b1')$$,'23505',null,'the same request cannot move to another decision');
select pg_temp.s202_as('11');
select is(pg_temp.s202_assign((select first_id from s202_state),'إبلاغ الكليات بالخطة','b2')->>'decision_id',(select first_id::text from s202_state),'the chair assigns on the first');
select throws_ok($$select api_v2.propose_meeting_assignment_batch_v2(pg_temp.s202_id('91'),'تكليف من شاشة قديمة',null,jsonb_build_array(jsonb_build_object('kind','user','id',pg_temp.s202_id('13'))),null,null,false,pg_temp.s202_id('b3'))$$,'23514',null,'an older screen must choose the decision once there are several');
select pg_temp.s202_as('14');
select throws_ok($$select pg_temp.s202_assign((select first_id from s202_state),'تكليف من جهة أخرى','b4')$$,'P0002',null,'another organisation does not see the decision');
select pg_temp.s202_as('11');
select is((select string_agg(decision_id::text||'='||n,',' order by decision_id::text) from (select row->>'decision_id' decision_id,count(*) n from jsonb_array_elements(api_v2.list_meeting_assignments_v2(pg_temp.s202_id('81'))->'assignments') row group by 1) x),
 (select string_agg(d::text||'=1',',' order by d::text) from s202_state, unnest(array[first_id,second_id]) d),'one assignment on each, none doubled by the repeat');

-- Removing.
select throws_ok($$select api_v2.remove_agenda_item_decision_v2((select second_id from s202_state),pg_temp.s202_token((select second_id from s202_state)))$$,'23514',null,'a decision with an assignment stays');
select throws_ok($$select api_v2.remove_agenda_item_decision_v2((select third_id from s202_state),now()-interval '1 day')$$,'PT409',null,'a stale screen does not remove');
select pg_temp.s202_as('13');
select throws_ok($$select api_v2.remove_agenda_item_decision_v2((select third_id from s202_state),pg_temp.s202_token((select third_id from s202_state)))$$,'42501',null,'a member cannot remove');
select pg_temp.s202_as('12');
select is((select string_agg(row->>'can_remove',',' order by ord) from jsonb_array_elements(api_v1.list_meeting_decisions(pg_temp.s202_id('81'))) with ordinality r(row,ord)),'false,true,false','only the free one is offered for removal');
create temporary table s202_removed as select decision_no from qarar_decisions.decisions where id=(select third_id from s202_state);
select lives_ok($$select api_v2.remove_agenda_item_decision_v2((select third_id from s202_state),pg_temp.s202_token((select third_id from s202_state)))$$,'the rapporteur removes the free one');
select is(api_v2.remove_agenda_item_decision_v2((select third_id from s202_state),now())->>'already_removed','true','removing it again changes nothing');
select is(pg_temp.s202_list('91'),'1:اعتماد الخطة كما عُرضت. / 2:تكليف اللجنة المالية بإعداد الموازنة.','the rest close the gap');
select ok(api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'نشر الخطة على موقع الجامعة.',pg_temp.s202_id('a4'))->>'decision_no' > (select decision_no from s202_removed),'the removed number is never given again');

-- A discussion-only item: one decision reads as today; the only decision is never removed.
select api_v1.update_agenda_discussion(pg_temp.s202_id('92'),'under_discussion','عرض التقرير على المجلس',pg_temp.s202_item_token('92'));
select api_v1.update_agenda_discussion(pg_temp.s202_id('92'),'discussed','ناقش المجلس التقرير',pg_temp.s202_item_token('92'));
select lives_ok($$select api_v2.record_agenda_item_decision_v2(pg_temp.s202_id('92'),'أحيط المجلس علماً بالتقرير.')$$,'a discussion-only item gets its decision');
select throws_ok($$select api_v2.remove_agenda_item_decision_v2(d.id,d.updated_at) from qarar_decisions.decisions d where d.agenda_item_id=pg_temp.s202_id('92')$$,'23514',null,'the only decision of a topic stays');
select lives_ok($$select api_v2.propose_meeting_assignment_batch_v2(pg_temp.s202_id('92'),'متابعة توصيات التقرير',null,jsonb_build_array(jsonb_build_object('kind','user','id',pg_temp.s202_id('13'))),null,null,false,pg_temp.s202_id('b5'))$$,'the earlier assignment contract works while there is one decision');
select api_v1.update_agenda_discussion(pg_temp.s202_id('93'),'under_discussion','عرض التقرير الثاني',pg_temp.s202_item_token('93'));
select api_v1.update_agenda_discussion(pg_temp.s202_id('93'),'discussed','ناقش المجلس التقرير الثاني',pg_temp.s202_item_token('93'));
select api_v2.record_agenda_item_decision_v2(pg_temp.s202_id('93'),'أحيط المجلس علماً بالتقرير الثاني.');
select is((api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('93'),'التوصية بنشر التقرير الثاني.',pg_temp.s202_id('a5'))->>'outcome_kind'),'acknowledgement','a discussion-only item takes several too');

-- The session ends and the minutes carry them all.
select pg_temp.s202_as('11');
select api_v1.complete_meeting_session(pg_temp.s202_id('81'),pg_temp.s202_meeting_token());
select is((select count(*)::int from qarar_decisions.decisions where meeting_id=pg_temp.s202_id('81')),6,'ending the session adds no default decision beside them');
select throws_ok($$select api_v2.add_agenda_item_decision_v2(pg_temp.s202_id('91'),'قرار بعد انتهاء الجلسة.',pg_temp.s202_id('a6'))$$,'55000',null,'no decision is added after the session');
select throws_ok($$select api_v2.remove_agenda_item_decision_v2(d.id,d.updated_at) from qarar_decisions.decisions d where d.agenda_item_id=pg_temp.s202_id('91') and d.item_order=3$$,'55000',null,'nor removed');
select lives_ok($$select api_v1.update_meeting_decision_text((select second_id from s202_state),'تكليف اللجنة المالية بإعداد الموازنة خلال شهر.',pg_temp.s202_token((select second_id from s202_state)))$$,'the text of any of them is still edited while the minutes are prepared');
update s202_state set draft=api_v1.generate_meeting_minutes_draft(pg_temp.s202_id('81'))->>'content_draft';
select ok((select draft from s202_state) like '%-1):** اعتماد الخطة كما عُرضت.%إبلاغ الكليات بالخطة%جهة التنفيذ:%-2):** تكليف اللجنة المالية بإعداد الموازنة خلال شهر.%إعداد الموازنة التقديرية%جهة التنفيذ:%-3):** نشر الخطة على موقع الجامعة.%','the minutes list the decisions in order, each with its assignments');
select ok((select draft from s202_state) ~ E'\\*\\*القرار \\([0-9]+\\):\\*\\* أحيط المجلس علماً بالتقرير\\.\n\n- تكليف: متابعة توصيات التقرير[^\n]*\n\n\\*\\*جهة التنفيذ:\\*\\* [^\n]+\n\n\\*\\*الموضوع','a topic with one decision reads exactly as before');
select is((select array_length(string_to_array(draft,'**الحيثيات:** ملخص المناقشة قبل التصويت'),1)-1 from s202_state),1,'the grounds are written once');

-- Submitting needs every decision, and approving the minutes settles the topic once.
select throws_ok($$select api_v1.submit_meeting_minutes(pg_temp.s202_id('81'),replace((select draft from s202_state),'نشر الخطة على موقع الجامعة.',''),(select updated_at from qarar_minutes.meeting_minutes where meeting_id=pg_temp.s202_id('81')))$$,'23514',null,'minutes missing one of them are not submitted');
select lives_ok($$select api_v1.submit_meeting_minutes(pg_temp.s202_id('81'),(select draft from s202_state),(select updated_at from qarar_minutes.meeting_minutes where meeting_id=pg_temp.s202_id('81')))$$,'complete minutes are');
reset role;
-- The vote moved the topic on to the next council; the minutes make it available there.
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('c2020000-0000-0000-0000-000000000023','c2020000-0000-0000-0000-000000000001','c2020000-0000-0000-0000-000000000021','next','Next Council');
update qarar_topics.topics set status='listed',current_unit_id=pg_temp.s202_id('23') where id=pg_temp.s202_id('71');
update qarar_meetings.agenda_items set voting_result='approved' where id=pg_temp.s202_id('91');
update qarar_minutes.meeting_minutes set status='approved',approved_at=clock_timestamp() where meeting_id=pg_temp.s202_id('81');
select is((select string_agg(distinct decision_status,',') from qarar_decisions.decisions where meeting_id=pg_temp.s202_id('81')),'approved','approving the minutes approves them all');
delete from qarar_topics.topic_status_history where topic_id=pg_temp.s202_id('71');
update qarar_topics.topics set status='listed' where id=pg_temp.s202_id('71');
delete from qarar_topics.topic_status_history where topic_id=pg_temp.s202_id('71');
create temporary table s202_release as select qarar_meetings.release_approved_agenda_topics_after_minutes(pg_temp.s202_id('81'),pg_temp.s202_id('11')) r;
select is((select (r->>'released')||'|'||((r->>'released')::int+(r->>'rejected')::int+(r->>'skipped')::int) from s202_release),'1|3','the topic is released once, and each item is counted once');
select is((select status||'|'||coalesce(routing_decision_id::text,'-') from qarar_topics.topics where id=pg_temp.s202_id('71')),'approved|-','a council decision is not taken for a regulation-routing one, which stopped the approval');
select ok((select bool_and(change_reason like '%القرارات DEC-%، DEC-%، DEC-%') from qarar_topics.topic_status_history where topic_id=pg_temp.s202_id('71') and to_status='approved'),'and the reason names every decision');
select throws_ok($$insert into qarar_decisions.decisions(organization_id,decision_no,topic_id,meeting_id,agenda_item_id,governance_unit_id,decision_text,issued_by_user_id)
 select organization_id,'DEC-S202-DUP',topic_id,meeting_id,agenda_item_id,governance_unit_id,'محاولة ترتيب مكرر.',issued_by_user_id from qarar_decisions.decisions where id=(select first_id from s202_state)$$,'23505',null,'the database refuses two decisions in one place');
select * from finish();
rollback;
