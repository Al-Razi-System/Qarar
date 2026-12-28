-- Owner's decision (28 December 2026), production, graduate council meeting MTG-2026-000005: every student has a topic of
-- their own. The collective topics TOP-2026-000073 (20 students), 040 (4) and 052 (3) become 27 topics, each with
-- its own agenda item in the place of the collective one, so the council can record a different decision for each student.
--   1. each topic is submitted through the regular contracts, completing the department and college stages with the same
--      evidence as the collective topic (its files are copied in storage first, see the data file);
--   2. a collective item WITHOUT a decision leaves the agenda. One WITH a decision (040, 052: «الموافقة») is handled only
--      when named (see the runs below): its full round and decision are kept in the audit log, the decision is cancelled and
--      detached, and each student's item waits for the chair to record the council's decision on it;
--   3. the collective topic is closed, its route cancelled, and its description points to nothing else: the audit links both.
-- TOP-2026-000053 (two students) stays whole: the chair already referred it to the department during the session.
-- No decision is recorded here, and no invitee is notified (agenda-change messages are off by the owner's decision).
-- Data: data/20261228_graduate_topics_per_student.json. Two runs, because the system accepts 20 prepared topics in 10 minutes and that
-- limit is kept: first as is (073), then 10 minutes later -v groups=TOP-2026-000040,TOP-2026-000052. Idempotent; -v dry_run=1 rolls back, -v rehearsal=1 fakes storage.
\set ON_ERROR_STOP 1
\set QUIET 1
\set spec `cat /tmp/20261228_graduate_topics_per_student.json`
\if :{?groups}
\else
\set groups 'TOP-2026-000073'
\endif
begin;
\set R '00000000-0000-0000-0000-000000000001'
select id as admin_id from qarar_iam.users where organization_id=:'R' and email='system.admin@demo.qarar.local' \gset
select id as meeting_id from qarar_meetings.meetings where organization_id=:'R' and meeting_no='MTG-2026-000005' and status='in_progress' for update \gset
create temp table spec as select doc from jsonb_array_elements(:'spec'::jsonb) t(doc);
create temp table grp on commit drop as
 select t.id topic_id, t.topic_no, t.workflow_instance_id, ai.id item_id, ai.agenda_order,
   exists(select 1 from qarar_voting.voting_rounds v where v.agenda_item_id=ai.id) or exists(select 1 from qarar_decisions.decisions d where d.agenda_item_id=ai.id) decided
 from qarar_topics.topics t join qarar_meetings.agenda_items ai on ai.topic_id=t.id and ai.meeting_id=:'meeting_id'
 where t.organization_id=:'R' and t.topic_no in (select doc->>'group' from spec) and t.topic_no = any(string_to_array(:'groups',','));
delete from spec where doc->>'group' not in (select topic_no from grp);
do $$ begin
 if exists(select 1 from grp g join qarar_voting.voting_rounds v on v.agenda_item_id=g.item_id where v.resolution_method<>'chair_unanimous' or exists(select 1 from qarar_voting.votes x where x.voting_round_id=v.id)) then
  raise exception 'a collective item has members'' votes; it cannot be split'; end if;
 if exists(select 1 from grp g join qarar_meetings.meeting_assignments a on a.agenda_item_id=g.item_id) or exists(select 1 from grp g join qarar_meetings.agenda_item_referrals r on r.agenda_item_id=g.item_id) then
  raise exception 'a collective item has assignments or a referral'; end if;
end $$;
\if :{?rehearsal}
insert into storage.objects(bucket_id,name,metadata) select 'qarar-evidence', f->>'path', jsonb_build_object('size',(f->>'size')::bigint,'mimetype',f->>'mime') from spec, jsonb_array_elements(doc->'files') f
 where not exists(select 1 from storage.objects o where o.bucket_id='qarar-evidence' and o.name=f->>'path');
\endif
create temp table type_versions as select tt.code, v2.id from qarar_governance.topic_type_versions_v2 v2 join qarar_governance.topic_types_v2 tt on tt.id=v2.topic_type_id where tt.organization_id=:'R' and v2.status='effective';
create temp table made(key text, topic_id uuid, topic_no text);
grant select on spec, type_versions to authenticated; grant all on made to authenticated;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub',:'admin_id','role','authenticated')::text, true) \gset ignore_
create function pg_temp.submit_topic(t jsonb) returns void language plpgsql as $$
declare v uuid; prior jsonb; f jsonb; r jsonb; req uuid := (t->>'request_id')::uuid;
begin
  select id into v from type_versions where code=t->>'type_code';
  prior := api_v2.prepare_typed_topic_v2(v,(t->>'unit_id')::uuid)#>'{data,prior_steps}';
  r := api_v2.save_typed_submission_draft_v2(req, jsonb_build_object('title',t->>'title','description',t->>'description','versionId',v,'unitId',t->>'unit_id',
    'evidence',(select jsonb_agg((e-'step')||jsonb_build_object('template_step_id',prior->((e->>'step')::int-1)->>'template_step_id') order by (e->>'step')::int) from jsonb_array_elements(t->'evidence') e)));
  if not coalesce((r->>'ok')::boolean,false) then raise exception 'draft %: %', t->>'key', r; end if;
  for f in select * from jsonb_array_elements(t->'files') loop
    r := api_v2.register_typed_submission_file_named_v2(req,(f->>'file_id')::uuid,f->>'name',f->>'display_name',f->>'path',f->>'mime',(f->>'size')::bigint,
      'https://qarar.prideidea.com/api/admin/typed-topics/files?submissionId='||req||'&fileId='||(f->>'file_id'),(f->>'evidence_index')::int);
    if not coalesce((r->>'ok')::boolean,false) then raise exception 'file %: %', t->>'key', r; end if;
  end loop;
  r := api_v2.submit_typed_submission_v2(req);
  if not coalesce((r->>'ok')::boolean,false) then raise exception 'submit %: %', t->>'key', r; end if;
  insert into made values (t->>'key',(r#>>'{data,topic_id}')::uuid,r#>>'{data,topic_no}');
end $$;
select count(pg_temp.submit_topic(doc)) from (select doc from spec order by doc->>'group' desc, (doc->>'position')::int) o \gset ignore_
reset role;
-- The collective items leave the agenda; what was recorded on them stays in the audit log.
alter table qarar_meetings.agenda_items disable trigger meeting_agenda_change_notification_events;
select count(qarar_audit.append_audit_log(:'R','agenda.item.split_per_student','agenda_items',g.item_id,
  jsonb_build_object('meeting_id',:'meeting_id','topic_id',g.topic_id,'topic_no',g.topic_no,'agenda_order',g.agenda_order,'reason','قرار مالك النظام: لكل طالب موضوع مستقل',
   'new_topics',(select jsonb_agg(m.topic_no order by m.topic_no) from made m join spec s on s.doc->>'key'=m.key where s.doc->>'group'=g.topic_no),
   'voting_rounds',(select jsonb_agg(to_jsonb(v)) from qarar_voting.voting_rounds v where v.agenda_item_id=g.item_id),
   'decisions',(select jsonb_agg(to_jsonb(d)) from qarar_decisions.decisions d where d.agenda_item_id=g.item_id)))) from grp g \gset ignore_
update qarar_decisions.decisions d set decision_status='draft' from grp g where d.agenda_item_id=g.item_id;
update qarar_decisions.decisions d set decision_status='cancelled', agenda_item_id=null from grp g where d.agenda_item_id=g.item_id;
delete from qarar_voting.voting_eligible_members e using qarar_voting.voting_rounds v, grp g where e.voting_round_id=v.id and v.agenda_item_id=g.item_id;
delete from qarar_voting.voting_rounds v using grp g where v.agenda_item_id=g.item_id;
delete from qarar_meetings.agenda_item_timers where agenda_item_id in (select item_id from grp);
delete from qarar_meetings.agenda_item_download_settings where agenda_item_id in (select item_id from grp);
delete from qarar_meetings.agenda_items where id in (select item_id from grp);
create temp table slots on commit drop as
 select id item_id, null::uuid topic_id, agenda_order a, 0 b from qarar_meetings.agenda_items where meeting_id=:'meeting_id'
 union all select gen_random_uuid(), m.topic_id, g.agenda_order, (s.doc->>'position')::int from made m join spec s on s.doc->>'key'=m.key join grp g on g.topic_no=s.doc->>'group';
create temp table placed on commit drop as select item_id, topic_id, row_number() over(order by a,b)::int n from slots;
update qarar_meetings.agenda_items set agenda_order=agenda_order+1000 where meeting_id=:'meeting_id';
update qarar_meetings.agenda_items ai set agenda_order=p.n from placed p where ai.id=p.item_id;
insert into qarar_meetings.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order,added_stage) select item_id,:'R',:'meeting_id',topic_id,n,'during_meeting' from placed where topic_id is not null;
select count(qarar_audit.append_audit_log(:'R','agenda.item.add','agenda_items',item_id,jsonb_build_object('meeting_id',:'meeting_id','topic_id',topic_id,'order',n,'reason','فصل الموضوع الجماعي: موضوع لكل طالب'))) from placed where topic_id is not null \gset ignore_
alter table qarar_meetings.agenda_items enable trigger meeting_agenda_change_notification_events;
-- The collective topics end here.
update qarar_governance.workflow_instance_steps s set status='cancelled',outcome_code='cancelled',comment='فُصل الموضوع إلى موضوع مستقل لكل طالب',updated_at=now() from grp g where s.workflow_instance_id=g.workflow_instance_id and s.status in ('active','pending');
update qarar_governance.workflow_instances w set status='cancelled',current_step_id=null,completed_at=now(),updated_at=now() from grp g where w.id=g.workflow_instance_id;
update qarar_topics.topics t set status='closed',routing_status='routing_blocked',current_workflow_step_id=null,updated_at=now() from grp g where t.id=g.topic_id;
update qarar_meetings.meetings set updated_at=now() where id=:'meeting_id' and exists(select 1 from grp);
\echo '== agenda'
select ai.agenda_order, t.topic_no, left(t.title_ar,95), ai.agenda_status, ai.voting_result, d.decision_no from qarar_meetings.agenda_items ai join qarar_topics.topics t on t.id=ai.topic_id left join qarar_decisions.decisions d on d.agenda_item_id=ai.id where ai.meeting_id=:'meeting_id' order by 1;
\if :{?dry_run}
rollback;
\echo 'dry run: rolled back'
\else
commit;
\echo 'committed'
\endif
