-- Every rejection offers the chair two choices; «return to the lower council» goes down every earlier council to the
-- first, adds a note to each earlier council's minutes for its chair and rapporteur to sign, closes the topic, and its
-- submitter submits it again as a new topic linked to the old one.
-- Owner decisions: 14 December 2026. Impact map: docs/engineering/impact/TOPIC_REJECTION_RETURN_TO_ORIGIN_20261214_AR.md
begin;
create extension if not exists pgtap;
select plan(38);
insert into public.organizations(id,code,name_ar) values('94100000-0000-0000-0000-000000000001','s194','الإعادة حتى المجلس الأول');
insert into auth.users(id,email) values
('94100000-0000-0000-0000-000000000011','dept-chair@s194.test'),('94100000-0000-0000-0000-000000000012','dept-rapporteur@s194.test'),
('94100000-0000-0000-0000-000000000013','college-chair@s194.test'),('94100000-0000-0000-0000-000000000014','college-rapporteur@s194.test'),
('94100000-0000-0000-0000-000000000015','univ-chair@s194.test'),('94100000-0000-0000-0000-000000000016','univ-member@s194.test'),
('94100000-0000-0000-0000-000000000017','submitter@s194.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('94100000-0000-0000-0000-000000000011','94100000-0000-0000-0000-000000000001','dept-chair@s194.test','رئيس مجلس القسم'),
('94100000-0000-0000-0000-000000000012','94100000-0000-0000-0000-000000000001','dept-rapporteur@s194.test','مقرر مجلس القسم'),
('94100000-0000-0000-0000-000000000013','94100000-0000-0000-0000-000000000001','college-chair@s194.test','رئيس مجلس الكلية'),
('94100000-0000-0000-0000-000000000014','94100000-0000-0000-0000-000000000001','college-rapporteur@s194.test','مقرر مجلس الكلية'),
('94100000-0000-0000-0000-000000000015','94100000-0000-0000-0000-000000000001','univ-chair@s194.test','رئيس مجلس الجامعة'),
('94100000-0000-0000-0000-000000000016','94100000-0000-0000-0000-000000000001','univ-member@s194.test','عضو مجلس الجامعة'),
('94100000-0000-0000-0000-000000000017','94100000-0000-0000-0000-000000000001','submitter@s194.test','مقدم الموضوع');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('94100000-0000-0000-0000-000000000021','94100000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('94100000-0000-0000-0000-000000000022','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000021','dept','مجلس القسم'),
('94100000-0000-0000-0000-000000000023','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000021','college','مجلس الكلية'),
('94100000-0000-0000-0000-000000000024','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000021','univ','مجلس الجامعة');
delete from public.roles where organization_id='94100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('94100000-0000-0000-0000-000000000031','94100000-0000-0000-0000-000000000001','council_chair','رئيس','governance_unit'),
('94100000-0000-0000-0000-000000000032','94100000-0000-0000-0000-000000000001','council_rapporteur','مقرر','governance_unit'),
('94100000-0000-0000-0000-000000000033','94100000-0000-0000-0000-000000000001','s194_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('94100000-0000-0000-0000-000000000041','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000011','94100000-0000-0000-0000-000000000022','94100000-0000-0000-0000-000000000031'),
('94100000-0000-0000-0000-000000000042','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000012','94100000-0000-0000-0000-000000000022','94100000-0000-0000-0000-000000000032'),
('94100000-0000-0000-0000-000000000043','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000013','94100000-0000-0000-0000-000000000023','94100000-0000-0000-0000-000000000031'),
('94100000-0000-0000-0000-000000000044','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000014','94100000-0000-0000-0000-000000000023','94100000-0000-0000-0000-000000000032'),
('94100000-0000-0000-0000-000000000045','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000015','94100000-0000-0000-0000-000000000024','94100000-0000-0000-0000-000000000031'),
('94100000-0000-0000-0000-000000000046','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000016','94100000-0000-0000-0000-000000000024','94100000-0000-0000-0000-000000000033'),
('94100000-0000-0000-0000-000000000047','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000017','94100000-0000-0000-0000-000000000022','94100000-0000-0000-0000-000000000033');

set local session_replication_role=replica;
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('94100000-0000-0000-0000-000000000051','94100000-0000-0000-0000-000000000001','TOP-S194','طلب اعتماد برنامج دراسي','94100000-0000-0000-0000-000000000024','94100000-0000-0000-0000-000000000017','approved');
insert into qarar_governance.workflow_templates(id,organization_id,code,name_ar,created_by_user_id) values
('94100000-0000-0000-0000-000000000061','94100000-0000-0000-0000-000000000001','s194','ثلاثة مجالس','94100000-0000-0000-0000-000000000011');
insert into qarar_governance.workflow_template_versions(id,organization_id,workflow_template_id,version_no,status,validation_status,created_by_user_id,activated_by_user_id,activated_at) values
('94100000-0000-0000-0000-000000000062','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000061',1,'active','valid','94100000-0000-0000-0000-000000000011','94100000-0000-0000-0000-000000000011',now());
insert into qarar_governance.workflow_template_steps(id,organization_id,workflow_template_version_id,step_code,name_ar,sequence_no,step_type,responsibility,governance_unit_id,is_initial,is_terminal,allowed_outcomes) values
('94100000-0000-0000-0000-000000000063','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000062','dept','مجلس القسم',1,'discussion','discuss','94100000-0000-0000-0000-000000000022',true,false,array['approved','rejected']),
('94100000-0000-0000-0000-000000000064','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000062','college','مجلس الكلية',2,'discussion','discuss','94100000-0000-0000-0000-000000000023',false,false,array['approved','rejected']),
('94100000-0000-0000-0000-000000000065','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000062','univ','مجلس الجامعة',3,'approval','final_approve','94100000-0000-0000-0000-000000000024',false,true,array['approved','rejected']);
insert into qarar_governance.topic_governance_mappings(id,organization_id,topic_id,governance_source,routing_status,routing_decision_id,workflow_template_version_id,snapshot,mapped_by_user_id) values
('94100000-0000-0000-0000-000000000066','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000051','regulated','routing_ready',gen_random_uuid(),'94100000-0000-0000-0000-000000000062','{}','94100000-0000-0000-0000-000000000011');
insert into qarar_governance.workflow_instances(id,organization_id,topic_id,topic_governance_mapping_id,workflow_template_version_id,status,current_step_id,started_by_user_id,snapshot) values
('94100000-0000-0000-0000-000000000067','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000051','94100000-0000-0000-0000-000000000066','94100000-0000-0000-0000-000000000062','active','94100000-0000-0000-0000-000000000070','94100000-0000-0000-0000-000000000017','{}');
insert into qarar_governance.workflow_instance_steps(id,organization_id,workflow_instance_id,template_step_id,sequence_no,status,assigned_unit_id,opened_at,acted_by_user_id,acted_at,outcome_code,comment,snapshot,action_version) values
('94100000-0000-0000-0000-000000000068','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000067','94100000-0000-0000-0000-000000000063',1,'completed','94100000-0000-0000-0000-000000000022',now()-interval '20 days','94100000-0000-0000-0000-000000000011',now()-interval '19 days','approved','أقرّه مجلس القسم','{}',1),
('94100000-0000-0000-0000-000000000069','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000067','94100000-0000-0000-0000-000000000064',2,'completed','94100000-0000-0000-0000-000000000023',now()-interval '10 days','94100000-0000-0000-0000-000000000013',now()-interval '9 days','approved','أقرّه مجلس الكلية','{}',1),
('94100000-0000-0000-0000-000000000070','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000067','94100000-0000-0000-0000-000000000065',3,'active','94100000-0000-0000-0000-000000000024',now(),null,null,null,null,'{}',0);
update qarar_topics.topics set governance_source='regulated',routing_status='routing_ready',workflow_template_version_id='94100000-0000-0000-0000-000000000062',workflow_instance_id='94100000-0000-0000-0000-000000000067',current_workflow_step_id='94100000-0000-0000-0000-000000000070' where id='94100000-0000-0000-0000-000000000051';
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('94100000-0000-0000-0000-000000000081','94100000-0000-0000-0000-000000000001','MTG-S194-D','94100000-0000-0000-0000-000000000022','اجتماع القسم',current_date-20,'94100000-0000-0000-0000-000000000011','closed'),
('94100000-0000-0000-0000-000000000082','94100000-0000-0000-0000-000000000001','MTG-S194-C','94100000-0000-0000-0000-000000000023','اجتماع الكلية',current_date-10,'94100000-0000-0000-0000-000000000013','closed'),
('94100000-0000-0000-0000-000000000085','94100000-0000-0000-0000-000000000001','MTG-S194-U','94100000-0000-0000-0000-000000000024','اجتماع الجامعة',current_date,'94100000-0000-0000-0000-000000000015','in_progress');
insert into public.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order,agenda_status) values
('94100000-0000-0000-0000-000000000083','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000081','94100000-0000-0000-0000-000000000051',1,'discussed'),
('94100000-0000-0000-0000-000000000084','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000082','94100000-0000-0000-0000-000000000051',1,'discussed'),
('94100000-0000-0000-0000-000000000086','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000085','94100000-0000-0000-0000-000000000051',1,'discussed');
insert into qarar_voting.voting_rounds(id,organization_id,meeting_id,agenda_item_id,round_number,status,eligible_voter_count,opened_by_user_id,workflow_instance_step_id) values
('94100000-0000-0000-0000-000000000087','94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000085','94100000-0000-0000-0000-000000000086',1,'open',2,'94100000-0000-0000-0000-000000000015','94100000-0000-0000-0000-000000000070');
set local session_replication_role=origin;
insert into qarar_minutes.meeting_minutes(organization_id,meeting_id,content_final,status,approved_at) values
('94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000081',E'qarar:markdown:v1\n# محضر اجتماع القسم\n\n**الموضوع الأول:** طلب اعتماد برنامج دراسي.\n\n**القرار (1):** الموافقة.','approved',now()-interval '19 days'),
('94100000-0000-0000-0000-000000000001','94100000-0000-0000-0000-000000000082',E'qarar:markdown:v1\n# محضر اجتماع الكلية\n\n**الموضوع الأول:** طلب اعتماد برنامج دراسي.\n\n**القرار (1):** الموافقة والرفع.','approved',now()-interval '9 days');
create temp table t194(k text primary key, v text) on commit drop;
grant all on t194 to authenticated;
insert into t194 select 'dept_text', content_final from qarar_minutes.meeting_minutes where meeting_id='94100000-0000-0000-0000-000000000081';

create function pg_temp.as_user(p uuid) returns void language sql as $$select set_config('request.jwt.claims', json_build_object('sub',p,'role','authenticated')::text, true)$$;
create function pg_temp.open_of(p_meeting uuid) returns jsonb language sql as $$select api_v2.get_minutes_amendments_v2(p_meeting)->'open'$$;
create function pg_temp.sign_open(p_meeting uuid) returns jsonb language sql as $$
  select api_v2.sign_minutes_amendment_v2((pg_temp.open_of(p_meeting)->>'id')::uuid,'[[[0,0],[5,8]]]'::jsonb,true,(pg_temp.open_of(p_meeting)->>'updated_at')::timestamptz)$$;
create function pg_temp.resolve(p_reason text, p_key uuid default gen_random_uuid()) returns jsonb language sql as $$
  select api_v2.return_rejected_topic_to_origin_v2('94100000-0000-0000-0000-000000000087',p_reason,p_key,0)$$;
grant execute on all functions in schema pg_temp to authenticated;

select has_function('api_v2','return_rejected_topic_to_origin_v2',array['uuid','text','uuid','integer'],'return-to-origin contract exists');
select has_function('api_v2','get_topic_origin_return_v2',array['uuid'],'origin-return read contract exists');
select has_function('api_v2','link_replacement_topic_v2',array['uuid','uuid'],'replacement link contract exists');

-- The college rapporteur has an amendment open on the college minutes, already signed.
set local role authenticated;
select pg_temp.as_user('94100000-0000-0000-0000-000000000014');
select api_v2.start_minutes_amendment_v2('94100000-0000-0000-0000-000000000082','spelling','تصحيح كلمة في قرار الكلية',gen_random_uuid());
select api_v2.save_minutes_amendment_v2((pg_temp.open_of('94100000-0000-0000-0000-000000000082')->>'id')::uuid,
  E'qarar:markdown:v1\n# محضر اجتماع الكلية\n\n**الموضوع الأول:** طلب اعتماد برنامج دراسي.\n\n**القرار (1):** الموافقة على الطلب ورفعه.',
  (pg_temp.open_of('94100000-0000-0000-0000-000000000082')->>'updated_at')::timestamptz);
select pg_temp.sign_open('94100000-0000-0000-0000-000000000082');
reset role;

-- No route transition says «the chair decides»: the rejection still waits for the chair.
select set_config('request.jwt.claims','{"sub":"94100000-0000-0000-0000-000000000015","role":"authenticated"}',true);
update qarar_voting.voting_rounds set status='closed',result='rejected',approve_count=0,reject_count=2,abstain_count=0,closed_by_user_id='94100000-0000-0000-0000-000000000015',closed_at=clock_timestamp() where id='94100000-0000-0000-0000-000000000087';
select is((select status from qarar_voting.rejected_vote_resolutions where voting_round_id='94100000-0000-0000-0000-000000000087'),'pending','every rejection waits for the chair to choose');
select is((select status from qarar_governance.workflow_instance_steps where id='94100000-0000-0000-0000-000000000070'),'active','the step stays active until the chair chooses');

set local role authenticated;
select pg_temp.as_user('94100000-0000-0000-0000-000000000015');
select is(api_v1.list_pending_rejected_vote_resolutions('94100000-0000-0000-0000-000000000085')#>>'{items,0,origin_unit_name_ar}','مجلس القسم','the chair sees where the return ends');
select is(api_v1.list_pending_rejected_vote_resolutions('94100000-0000-0000-0000-000000000085')#>>'{items,0,suggested_resolution}','final_reject','with no route setting the suggestion is to end the topic');
select pg_temp.as_user('94100000-0000-0000-0000-000000000016');
select throws_ok($$select pg_temp.resolve('مخالف لشروط اعتماد البرامج')$$,'42501',null,'a member cannot resolve the rejection');
select pg_temp.as_user('94100000-0000-0000-0000-000000000015');
select throws_ok($$select pg_temp.resolve('قصير')$$,'22023',null,'the reason is required');
select throws_ok($$select api_v1.resolve_rejected_vote('94100000-0000-0000-0000-000000000087','return_previous','مخالف لشروط اعتماد البرامج',gen_random_uuid(),0)$$,'22023',null,'the one-step return is no longer offered');
select lives_ok($$select pg_temp.resolve('مخالف لشروط اعتماد البرامج الدراسية.','94100000-0000-0000-0000-0000000000a1')$$,'the university chair returns the topic to the lower council');
select lives_ok($$select pg_temp.resolve('مخالف لشروط اعتماد البرامج الدراسية.','94100000-0000-0000-0000-0000000000a1')$$,'the same request again is harmless');
reset role;

select is((select resolution from qarar_voting.rejected_vote_resolutions where voting_round_id='94100000-0000-0000-0000-000000000087'),'return_to_origin','the choice is recorded');
select is((select outcome_kind from qarar_decisions.decisions where agenda_item_id='94100000-0000-0000-0000-000000000086'),'return','the meeting records a return decision');
select ok((select decision_text like '%مخالف لشروط اعتماد البرامج الدراسية%' and decision_text like '%مجلس القسم%' from qarar_decisions.decisions where agenda_item_id='94100000-0000-0000-0000-000000000086'),'the decision states the reason and where the topic goes');
select ok((select position('..' in decision_text)=0 from qarar_decisions.decisions where agenda_item_id='94100000-0000-0000-0000-000000000086'),'the decision does not end the reason with a second full stop');
select is((select string_agg(sequence_no||':'||status,',' order by sequence_no) from qarar_governance.workflow_instance_steps where workflow_instance_id='94100000-0000-0000-0000-000000000067'),'1:returned,2:returned,3:rejected','every earlier council is passed back down');
select is((select status||':'||coalesce(current_step_id::text,'none') from qarar_governance.workflow_instances where id='94100000-0000-0000-0000-000000000067'),'rejected:none','the route ends');
select is((select status from qarar_topics.topics where id='94100000-0000-0000-0000-000000000051'),'rejected','the old topic is closed');
select is((select array_to_string(passed_unit_ids,',') from qarar_governance.topic_origin_returns where topic_id='94100000-0000-0000-0000-000000000051'),
  '94100000-0000-0000-0000-000000000023,94100000-0000-0000-0000-000000000022','the return passes the college, then the department');

-- The earlier minutes receive the note; the official text waits for their chair and rapporteur.
select is((select a.amendment_kind||':'||a.status from qarar_minutes.minute_amendments a join qarar_minutes.meeting_minutes mm on mm.id=a.minute_id where mm.meeting_id='94100000-0000-0000-0000-000000000081'),'return_note:draft','the department minutes receive a note to sign');
select ok((select a.content_after like '%أُعيد هذا الموضوع%مجلس الجامعة%مخالف لشروط اعتماد البرامج الدراسية%' from qarar_minutes.minute_amendments a join qarar_minutes.meeting_minutes mm on mm.id=a.minute_id where mm.meeting_id='94100000-0000-0000-0000-000000000081'),'the note names the council and the reason');
select is((select content_final from qarar_minutes.meeting_minutes where meeting_id='94100000-0000-0000-0000-000000000081'),(select v from t194 where k='dept_text'),'the department minutes are unchanged until signed');
select ok((select a.content_after like '%الموافقة على الطلب ورفعه%أُعيد هذا الموضوع%' and a.status='draft' and a.rapporteur_signed_at is null from qarar_minutes.minute_amendments a join qarar_minutes.meeting_minutes mm on mm.id=a.minute_id where mm.meeting_id='94100000-0000-0000-0000-000000000082' and a.status in ('draft','awaiting_signatures')),'an open amendment receives the note and its signature is dropped');
select is((select count(*)::int from qarar_minutes.minute_amendments a join qarar_minutes.meeting_minutes mm on mm.id=a.minute_id where mm.meeting_id='94100000-0000-0000-0000-000000000081'),1,'repeating the request adds no second note');
select ok(exists(select 1 from qarar_governance.user_notifications where user_id='94100000-0000-0000-0000-000000000017' and source_id='94100000-0000-0000-0000-000000000051'),'the submitter is told');
select ok(exists(select 1 from qarar_governance.user_notifications where user_id='94100000-0000-0000-0000-000000000011' and source_type='minute_amendment'),'the department chair is asked to sign the note');
select ok(exists(select 1 from qarar_audit.audit_logs where entity_id='94100000-0000-0000-0000-000000000051' and action='topic.returned_to_origin'),'the return is audited');

select ok((select position('..' in a.content_after)=0 and position('(TOP-S194)' in a.content_after)=0 from qarar_minutes.minute_amendments a join qarar_minutes.meeting_minutes mm on mm.id=a.minute_id where mm.meeting_id='94100000-0000-0000-0000-000000000081'),'the note has no second full stop and no bracketed topic number');
-- The returned topic (no category, as live topics have) still opens for its submitter.
set local role authenticated;
select pg_temp.as_user('94100000-0000-0000-0000-000000000017');
select is(api_v1.get_topic_detail('94100000-0000-0000-0000-000000000051')->>'status','rejected','the submitter opens the returned topic, which has no category');
reset role;

-- The department chair and rapporteur sign the note.
set local role authenticated;
select pg_temp.as_user('94100000-0000-0000-0000-000000000011'); select pg_temp.sign_open('94100000-0000-0000-0000-000000000081');
select pg_temp.as_user('94100000-0000-0000-0000-000000000012');
select lives_ok($$select pg_temp.sign_open('94100000-0000-0000-0000-000000000081')$$,'the department rapporteur signs the note');
reset role;
select ok((select content_final like '%أُعيد هذا الموضوع%' from qarar_minutes.meeting_minutes where meeting_id='94100000-0000-0000-0000-000000000081'),'the signed note is part of the department minutes');

-- The submitter submits it again as a new topic.
set local session_replication_role=replica;
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('94100000-0000-0000-0000-000000000053','94100000-0000-0000-0000-000000000001','TOP-S194-NEW','طلب اعتماد برنامج دراسي بعد الاستيفاء','94100000-0000-0000-0000-000000000022','94100000-0000-0000-0000-000000000017','new');
set local session_replication_role=origin;
set local role authenticated;
select pg_temp.as_user('94100000-0000-0000-0000-000000000016');
select throws_ok($$select api_v2.link_replacement_topic_v2('94100000-0000-0000-0000-000000000051','94100000-0000-0000-0000-000000000053')$$,'42501',null,'only the submitter links the new topic');
select pg_temp.as_user('94100000-0000-0000-0000-000000000017');
select lives_ok($$select api_v2.link_replacement_topic_v2('94100000-0000-0000-0000-000000000051','94100000-0000-0000-0000-000000000053')$$,'the submitter links the new topic');
select is(jsonb_typeof(api_v1.get_topic_workflow('94100000-0000-0000-0000-000000000053')->'steps'),'array','a topic whose route has not started reads an empty list of steps, not the text []');
select throws_ok($$select api_v2.link_replacement_topic_v2('94100000-0000-0000-0000-000000000051','94100000-0000-0000-0000-000000000053')$$,'55000',null,'a returned topic is replaced once');
select is(api_v2.get_topic_origin_return_v2('94100000-0000-0000-0000-000000000051')->>'replaced_by_topic_id','94100000-0000-0000-0000-000000000053','the old topic points to its replacement');
select is(api_v2.get_topic_origin_return_v2('94100000-0000-0000-0000-000000000053')->>'replaces_topic_id','94100000-0000-0000-0000-000000000051','the new topic points to the one it replaces');

select * from finish();
rollback;
