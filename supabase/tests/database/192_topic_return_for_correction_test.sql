-- The council chair returns a topic to its submitter for a clerical or a substantive correction; the submitter edits
-- only the places named; resubmission keeps a new version and goes back to the same council or to the first one.
-- Impact map: docs/engineering/impact/TOPIC_RETURN_FOR_CORRECTION_20261213_AR.md
begin;
create extension if not exists pgtap;
select plan(25);

insert into public.organizations(id,code,name_ar) values
('e2000000-0000-0000-0000-000000000001','s192','Cross council return');
insert into auth.users(id,email) values
('e2000000-0000-0000-0000-000000000011','first-chair@s192.test'),
('e2000000-0000-0000-0000-000000000012','second-chair@s192.test'),
('e2000000-0000-0000-0000-000000000013','rapporteur@s192.test'),
('e2000000-0000-0000-0000-000000000014','submitter@s192.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('e2000000-0000-0000-0000-000000000011','e2000000-0000-0000-0000-000000000001','first-chair@s192.test','رئيس المجلس الأول'),
('e2000000-0000-0000-0000-000000000012','e2000000-0000-0000-0000-000000000001','second-chair@s192.test','رئيس المجلس الثاني'),
('e2000000-0000-0000-0000-000000000013','e2000000-0000-0000-0000-000000000001','rapporteur@s192.test','مقرر المجلس الثاني'),
('e2000000-0000-0000-0000-000000000014','e2000000-0000-0000-0000-000000000001','submitter@s192.test','مقدم الموضوع');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('e2000000-0000-0000-0000-000000000021','e2000000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('e2000000-0000-0000-0000-000000000022','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000021','first','المجلس الأول'),
('e2000000-0000-0000-0000-000000000023','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000021','second','المجلس الثاني');
delete from public.roles where organization_id='e2000000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('e2000000-0000-0000-0000-000000000031','e2000000-0000-0000-0000-000000000001','council_chair','رئيس مجلس','governance_unit'),
('e2000000-0000-0000-0000-000000000032','e2000000-0000-0000-0000-000000000001','council_rapporteur','مقرر مجلس','governance_unit');
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
values
('e2000000-0000-0000-0000-000000000001','agenda.manage','agenda','manage','governance_unit','إدارة جدول الأعمال'),
('e2000000-0000-0000-0000-000000000001','topics.refer','topics','refer','governance_unit','إدارة إحالات الموضوع')
on conflict do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select 'e2000000-0000-0000-0000-000000000001',r.id,p.id from public.roles r cross join public.permissions p
where r.organization_id='e2000000-0000-0000-0000-000000000001' and r.code in ('council_chair','council_rapporteur')
  and p.organization_id=r.organization_id and p.code in ('agenda.manage','topics.refer');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('e2000000-0000-0000-0000-000000000041','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000011','e2000000-0000-0000-0000-000000000022','e2000000-0000-0000-0000-000000000031'),
('e2000000-0000-0000-0000-000000000042','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000012','e2000000-0000-0000-0000-000000000023','e2000000-0000-0000-0000-000000000031'),
('e2000000-0000-0000-0000-000000000043','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000013','e2000000-0000-0000-0000-000000000023','e2000000-0000-0000-0000-000000000032');

set local session_replication_role=replica;
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('e2000000-0000-0000-0000-000000000051','e2000000-0000-0000-0000-000000000001','TOP-S192','اعتماد درجات طلبة الماجستير','e2000000-0000-0000-0000-000000000023','e2000000-0000-0000-0000-000000000014','approved');
insert into qarar_governance.workflow_templates(id,organization_id,code,name_ar,created_by_user_id) values
('e2000000-0000-0000-0000-000000000061','e2000000-0000-0000-0000-000000000001','s192','مسار مجلسين','e2000000-0000-0000-0000-000000000011');
insert into qarar_governance.workflow_template_versions(id,organization_id,workflow_template_id,version_no,status,validation_status,created_by_user_id,activated_by_user_id,activated_at) values
('e2000000-0000-0000-0000-000000000062','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000061',1,'active','valid','e2000000-0000-0000-0000-000000000011','e2000000-0000-0000-0000-000000000011',now());
insert into qarar_governance.workflow_template_steps(id,organization_id,workflow_template_version_id,step_code,name_ar,sequence_no,step_type,responsibility,governance_unit_id,is_initial,is_terminal,allowed_outcomes) values
('e2000000-0000-0000-0000-000000000063','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000062','first','مناقشة المجلس الأول',1,'discussion','discuss','e2000000-0000-0000-0000-000000000022',true,false,array['approved','rejected']),
('e2000000-0000-0000-0000-000000000064','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000062','second','اعتماد المجلس الثاني',2,'approval','final_approve','e2000000-0000-0000-0000-000000000023',false,true,array['approved','rejected']);
insert into qarar_governance.topic_governance_mappings(id,organization_id,topic_id,governance_source,routing_status,routing_decision_id,workflow_template_version_id,snapshot,mapped_by_user_id) values
('e2000000-0000-0000-0000-000000000065','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000051','regulated','routing_ready',gen_random_uuid(),'e2000000-0000-0000-0000-000000000062','{}','e2000000-0000-0000-0000-000000000011');
insert into qarar_governance.workflow_instances(id,organization_id,topic_id,topic_governance_mapping_id,workflow_template_version_id,status,current_step_id,started_by_user_id,snapshot) values
('e2000000-0000-0000-0000-000000000066','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000051','e2000000-0000-0000-0000-000000000065','e2000000-0000-0000-0000-000000000062','active','e2000000-0000-0000-0000-000000000068','e2000000-0000-0000-0000-000000000011','{}');
insert into qarar_governance.workflow_instance_steps(id,organization_id,workflow_instance_id,template_step_id,sequence_no,status,assigned_unit_id,opened_at,acted_by_user_id,acted_at,outcome_code,comment,snapshot,action_version) values
('e2000000-0000-0000-0000-000000000067','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000066','e2000000-0000-0000-0000-000000000063',1,'completed','e2000000-0000-0000-0000-000000000022',now()-interval '2 days','e2000000-0000-0000-0000-000000000011',now()-interval '1 day','approved','اعتمد المجلس الأول','{}',1),
('e2000000-0000-0000-0000-000000000068','e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000066','e2000000-0000-0000-0000-000000000064',2,'active','e2000000-0000-0000-0000-000000000023',now(),null,null,null,null,'{}',0);
update qarar_topics.topics set governance_source='regulated',routing_status='routing_ready',workflow_template_version_id='e2000000-0000-0000-0000-000000000062',workflow_instance_id='e2000000-0000-0000-0000-000000000066',current_workflow_step_id='e2000000-0000-0000-0000-000000000068' where id='e2000000-0000-0000-0000-000000000051';
set local session_replication_role=origin;
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('e2000000-0000-0000-0000-000000000071','e2000000-0000-0000-0000-000000000001','MTG-S192','e2000000-0000-0000-0000-000000000023','اجتماع المجلس الثاني',current_date,'e2000000-0000-0000-0000-000000000012','draft');


update qarar_topics.topics set description='الطالب: احمد على' where id='e2000000-0000-0000-0000-000000000051';
create temp table t192(k text primary key, v text) on commit drop;
grant all on t192 to authenticated;
create function pg_temp.ver() returns integer language sql as $$ select action_version from qarar_governance.workflow_instance_steps where id=(select current_workflow_step_id from qarar_topics.topics where id='e2000000-0000-0000-0000-000000000051') $$;
create function pg_temp.view() returns jsonb language sql as $$ select api_v2.get_topic_return_correction_v2('e2000000-0000-0000-0000-000000000051') $$;
insert into t192 values('v', pg_temp.ver()::text);

select has_function('api_v2','return_topic_for_correction_v2',array['uuid','text','text','text[]','uuid','integer'],'return-for-correction contract exists');
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000013","role":"authenticated"}',true);
select throws_ok($$select api_v2.return_topic_for_correction_v2('e2000000-0000-0000-0000-000000000051','clerical','تصحيح اسم الطالب في الوصف',array['description'],gen_random_uuid(),(select v::int from t192 where k='v'))$$,'42501',null,'the rapporteur cannot return for correction');
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000014","role":"authenticated"}',true);
select throws_ok($$select api_v2.return_topic_for_correction_v2('e2000000-0000-0000-0000-000000000051','clerical','تصحيح اسم الطالب في الوصف',array['description'],gen_random_uuid(),(select v::int from t192 where k='v'))$$,'42501',null,'the submitter cannot return their own topic');
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000012","role":"authenticated"}',true);
select is((pg_temp.view()->>'can_return')::boolean,true,'the chair of the council holding the topic may return it');
select lives_ok($$select api_v2.return_topic_for_correction_v2('e2000000-0000-0000-0000-000000000051','clerical','تصحيح اسم الطالب في الوصف',array['description'],'e2000000-0000-0000-0000-000000000091',(select v::int from t192 where k='v'))$$,'the chair returns it for a clerical correction');
select throws_ok($$select api_v2.return_topic_for_correction_v2('e2000000-0000-0000-0000-000000000051','clerical','تصحيح آخر للعنوان',array['title_ar'],gen_random_uuid(),0)$$,'55000',null,'a second return waits for the first');
reset role;
select is((select status||'|'||routing_status from qarar_topics.topics where id='e2000000-0000-0000-0000-000000000051'),'returned|routing_blocked','the topic waits for its submitter');
select is((select string_agg(sequence_no||':'||status,',' order by sequence_no) from qarar_governance.workflow_instance_steps where workflow_instance_id='e2000000-0000-0000-0000-000000000066'),'1:completed,2:returned','a clerical return leaves the first council''s approval standing');
select is((select count(*)::int from qarar_governance.topic_versions where topic_id='e2000000-0000-0000-0000-000000000051'),1,'the original is kept as version 1');
insert into t192 select 's2', action_version::text from qarar_governance.workflow_instance_steps where id='e2000000-0000-0000-0000-000000000068';
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000014","role":"authenticated"}',true);
select throws_ok($$select api_v1.resubmit_returned_topic('e2000000-0000-0000-0000-000000000051',gen_random_uuid(),(select v::int from t192 where k='s2'))$$,'23514',null,'resubmitting without the correction is refused');
select throws_ok($$select api_v2.save_topic_correction_v2((pg_temp.view()->'open_correction'->>'id')::uuid,'عنوان مختلف تماماً للموضوع',null,(pg_temp.view()->>'topic_updated_at')::timestamptz)$$,'23514',null,'the title is locked when the council did not name it');
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000012","role":"authenticated"}',true);
select throws_ok($$select api_v2.save_topic_correction_v2((pg_temp.view()->'open_correction'->>'id')::uuid,null,'الطالب: أحمد علي',(pg_temp.view()->>'topic_updated_at')::timestamptz)$$,'42501',null,'only the submitter corrects');
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000014","role":"authenticated"}',true);
select lives_ok($$select api_v2.save_topic_correction_v2((pg_temp.view()->'open_correction'->>'id')::uuid,null,'الطالب: أحمد علي',(pg_temp.view()->>'topic_updated_at')::timestamptz)$$,'the submitter corrects the description');
reset role;
select throws_ok($$insert into qarar_topics.topic_attachments(organization_id,topic_id,file_name,file_url,mime_type,file_size_bytes,uploaded_by_user_id) values('e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000051','كشف.pdf','https://x.test/a','application/pdf',1,'e2000000-0000-0000-0000-000000000014')$$,'23514',null,'an attachment cannot be added when the council did not name the attachments');
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000014","role":"authenticated"}',true);
select lives_ok($$select api_v1.resubmit_returned_topic('e2000000-0000-0000-0000-000000000051',gen_random_uuid(),(select v::int from t192 where k='s2'))$$,'the corrected topic is resubmitted');
reset role;
select is((select current_unit_id from qarar_topics.topics where id='e2000000-0000-0000-0000-000000000051'),'e2000000-0000-0000-0000-000000000023'::uuid,'a clerical correction returns to the same council');
select is((select string_agg(version_no||':'||coalesce(description,''),',' order by version_no) from qarar_governance.topic_versions where topic_id='e2000000-0000-0000-0000-000000000051'),'1:الطالب: احمد على,2:الطالب: أحمد علي','both versions are kept');

-- A substantive change goes back to the first council.
insert into t192 values('v2', pg_temp.ver()::text);
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000012","role":"authenticated"}',true);
select lives_ok($$select api_v2.return_topic_for_correction_v2('e2000000-0000-0000-0000-000000000051','substantive','تغيير الطلب ليشمل الدفعة السابعة',array['title_ar','attachments'],gen_random_uuid(),(select v::int from t192 where k='v2'))$$,'the chair returns it for a substantive change');
reset role;
select is((select string_agg(sequence_no||':'||status,',' order by sequence_no) from qarar_governance.workflow_instance_steps where workflow_instance_id='e2000000-0000-0000-0000-000000000066'),'1:returned,2:returned','a substantive return reopens the whole route');
insert into t192 select 's1', action_version::text from qarar_governance.workflow_instance_steps where id='e2000000-0000-0000-0000-000000000067';
select lives_ok($$insert into qarar_topics.topic_attachments(organization_id,topic_id,file_name,file_url,mime_type,file_size_bytes,uploaded_by_user_id) values('e2000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000051','كشف الدفعة السابعة.pdf','https://x.test/b','application/pdf',1,'e2000000-0000-0000-0000-000000000014')$$,'the attachments may change when the council named them');
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"e2000000-0000-0000-0000-000000000014","role":"authenticated"}',true);
select lives_ok($$select api_v2.save_topic_correction_v2((pg_temp.view()->'open_correction'->>'id')::uuid,'اعتماد درجات طلبة الماجستير للدفعتين السادسة والسابعة',null,(pg_temp.view()->>'topic_updated_at')::timestamptz)$$,'the submitter changes the title');
select lives_ok($$select api_v1.resubmit_returned_topic('e2000000-0000-0000-0000-000000000051',gen_random_uuid(),(select v::int from t192 where k='s1'))$$,'and resubmits');
reset role;
select is((select current_unit_id from qarar_topics.topics where id='e2000000-0000-0000-0000-000000000051'),'e2000000-0000-0000-0000-000000000022'::uuid,'a substantive change starts again at the first council');
select is((select count(*)::int from qarar_governance.topic_versions where topic_id='e2000000-0000-0000-0000-000000000051'),3,'three versions are kept');
select is((select count(*)::int from qarar_governance.topic_return_corrections where topic_id='e2000000-0000-0000-0000-000000000051' and status='resubmitted'),2,'both corrections are closed');
select * from finish();
rollback;
