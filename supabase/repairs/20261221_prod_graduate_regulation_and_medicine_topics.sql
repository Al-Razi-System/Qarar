-- Owner's request (21 December 2026, evening), production, جامعة الرازي:
--   1. delete Dr. Fawz Abu Al-Ghaith's duplicate account (fawz.abualghaith@demo.qarar.local);
--   2. activate the graduate-studies council regulation and link the graduate topic types to its articles;
--   3. submit, as the system administrator, the topics whose lower-council minutes the owner sent, completing the
--      earlier stages of their route («استكمال مسار سابق»).
--
-- 1. The duplicate is not empty: it holds the chair seat of مجلس قسم صحة المجتمع والتغذية, which the real account
--    (f.abwalghayth@alraziuni.edu.ye) lacks; that seat moves to the real account. Its two «تهيئة تجريبية» member seats
--    (the same department, and مجلس كلية الطب where the real account already sits) are removed with the duplicate
--    «absent» record they produced in MTG-2026-000003, where the real account is recorded present.
-- 2. The regulation is activated the way the regulation library publishes a clause (set_item_publication), one
--    clause at a time, as the system administrator. Topic types keep their college-regulation basis and gain the
--    graduate-regulation articles, each as a new version through the administration contracts.
-- 3. Only topics that do not exist yet: the College of Administrative Sciences topics in these minutes are already
--    on the agenda of MTG-2026-000004 and reach this council when that meeting decides them; the College of Medicine
--    meeting no. 6 (MTG-2026-000003) entered 3 of its 11 items, so its 7 other graduate items are submitted here
--    from data/20261221_medicine_graduate_topics.json. Their files are uploaded to storage first (same paths as the
--    submission screen); registration verifies each stored object.
-- Idempotent: every step checks what is already done. psql -v dry_run=1 rolls back; -v rehearsal=1 fakes the
-- storage objects on a database copy without a storage service.
\set ON_ERROR_STOP 1
\set QUIET 1
\set spec `cat /tmp/20261221_medicine_graduate_topics.json`
begin;
\set R '00000000-0000-0000-0000-000000000001'
select id as admin_id from qarar_iam.users where organization_id=:'R' and email='system.admin@demo.qarar.local' \gset
create temp table repair_log(step text, detail text) on commit drop;
grant all on repair_log to authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Dr. Fawz's duplicate account.
-- ---------------------------------------------------------------------------------------------------------------
select id as dup from qarar_iam.users where organization_id=:'R' and email='fawz.abualghaith@demo.qarar.local' \gset
\if :{?dup}
select id as real_fawz from qarar_iam.users where organization_id=:'R' and email='f.abwalghayth@alraziuni.edu.ye' \gset
update qarar_iam.memberships m set user_id=:'real_fawz', updated_at=clock_timestamp()
 where m.user_id=:'dup' and m.membership_status='active' and m.membership_title='رئيس المجلس'
   and not exists (select 1 from qarar_iam.memberships x where x.user_id=:'real_fawz' and x.governance_unit_id=m.governance_unit_id and x.membership_status='active');
create temp table dup_memberships as select id from qarar_iam.memberships where user_id=:'dup';
set local session_replication_role = replica;
delete from qarar_voting.voting_eligible_members where membership_id in (select id from dup_memberships);
delete from qarar_attendance.attendance_events where subject_user_id=:'dup';
delete from qarar_attendance.attendance_history where user_id=:'dup';
delete from qarar_attendance.attendance_records where user_id=:'dup' or membership_id in (select id from dup_memberships);
delete from qarar_governance.notification_deliveries where recipient_user_id=:'dup';
delete from qarar_governance.user_notifications where user_id=:'dup';
delete from qarar_iam.user_sessions where user_id=:'dup';
delete from qarar_iam.memberships where id in (select id from dup_memberships);
delete from qarar_iam.users where id=:'dup';
set local session_replication_role = origin;
delete from auth.users where id=:'dup';
insert into repair_log values ('حساب فوز المكرر', 'نُقل مقعد رئاسة مجلس قسم صحة المجتمع والتغذية إلى الحساب الحقيقي وحُذف المكرر');
select qarar_audit.append_audit_log(:'R','maintenance.duplicate_user.merged','users',:'real_fawz'::uuid,
  jsonb_build_object('removed_user_id',:'dup','removed_email','fawz.abualghaith@demo.qarar.local','moved','chair seat of مجلس قسم صحة المجتمع والتغذية','requested_by','owner')) \gset ignore_
\endif

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Activate the graduate-studies council regulation, clause by clause, as the system administrator.
-- ---------------------------------------------------------------------------------------------------------------
select p.id as grad_policy, v.id as grad_draft from qarar_governance.policies p join qarar_governance.policy_versions v on v.policy_id=p.id
 where p.organization_id=:'R' and p.name_ar='لائحة مجلس الدراسات العليا والبحث العلمي' and v.legal_status='draft' \gset
create temp table grad_pending as select i.id, i.sort_order from qarar_governance.policy_items i
 where i.policy_version_id=:'grad_draft' and i.item_type not in ('chapter','section')
   and not exists (select 1 from qarar_governance.policy_items e join qarar_governance.policy_versions v on v.id=e.policy_version_id
                   where v.policy_id=:'grad_policy' and v.legal_status='effective' and e.item_code=i.item_code and e.is_active);
grant select on grad_pending to authenticated;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub',:'admin_id','role','authenticated')::text, true) \gset ignore_
create or replace function pg_temp.publish_all(p_policy uuid, p_draft uuid) returns int language plpgsql as $$
declare it record; lib jsonb; n int := 0; begin
  for it in select id from grad_pending order by sort_order loop
    lib := api_v2.admin_get_regulation_library_v2(p_policy);
    perform api_v2.admin_save_regulation_library_v2(p_policy, 'set_item_publication',
      jsonb_build_object('version_id', p_draft, 'item_id', it.id, 'is_active', true), lib->>'revision', gen_random_uuid());
    n := n + 1;
  end loop;
  return n;
end $$;
select pg_temp.publish_all(:'grad_policy', :'grad_draft') as published \gset
reset role;
insert into repair_log values ('تفعيل لائحة مجلس الدراسات العليا', :'published'||' بنداً نُشر');

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Link the graduate topic types to the regulation's articles (new version of each; old basis kept).
-- ---------------------------------------------------------------------------------------------------------------
create or replace function pg_temp.bundle_of(p_code text) returns uuid language sql as $$
  select b.id from qarar_governance.governance_bundles_v2 b join qarar_governance.topic_type_versions_v2 v on v.id=b.topic_type_version_id
  join qarar_governance.topic_types_v2 t on t.id=v.topic_type_id where t.code=p_code and b.status='effective' order by b.created_at desc limit 1 $$;
create temp table type_links(code text, item_code text);
insert into type_links values
 ('typ_2026_000042','ART-2026-000103'),('typ_2026_000042','ART-2026-000105'),
 ('typ_2026_000061','ART-2026-000103'),('typ_2026_000061','ART-2026-000105'),
 ('typ_2026_000043','ART-2026-000102'),('typ_2026_000043','ART-2026-000104'),
 ('typ_2026_000060','ART-2026-000100'),
 ('typ_2026_000045','ART-2026-000097'),('typ_2026_000046','ART-2026-000097'),
 ('typ_2026_000062','ART-2026-000096'),('typ_2026_000062','ART-2026-000097');
create temp table link_targets as
 select l.code, pg_temp.bundle_of(l.code) bundle, jsonb_agg(e.id) items
 from type_links l join qarar_governance.policy_items e on e.item_code=l.item_code and e.is_active
 join qarar_governance.policy_versions v on v.id=e.policy_version_id and v.legal_status='effective' and v.policy_id=:'grad_policy'
 group by l.code;
grant select on link_targets to authenticated;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub',:'admin_id','role','authenticated')::text, true) \gset ignore_
create or replace function pg_temp.add_sources(p_bundle uuid, p_items jsonb) returns void language plpgsql as $$
declare cur jsonb; draft jsonb; d jsonb; sources jsonb; saved jsonb; activated jsonb;
begin
  cur := api_v2.get_governance_bundle_v2(p_bundle)->'data';
  sources := coalesce((select jsonb_agg(s->'id') from jsonb_array_elements(cur#>'{authoring,source_items}') s), '[]'::jsonb);
  if (select bool_and(sources @> jsonb_build_array(x)) from jsonb_array_elements(p_items) x) then
    insert into repair_log values ('ربط ببنود اللائحة', (cur#>>'{topic_type,name_ar}')||' — مربوط سابقاً'); return;
  end if;
  sources := (select jsonb_agg(distinct x) from jsonb_array_elements(sources || p_items) x);
  draft := api_v2.manage_topic_type_v2(p_bundle, 'begin_edit', (cur#>>'{bundle,lock_version}')::int, gen_random_uuid(), null)->'data';
  d := api_v2.get_governance_bundle_v2((draft->>'bundle_id')::uuid)->'data';
  saved := api_v2.save_governance_bundle_draft_v2((draft->>'bundle_id')::uuid, (draft->>'lock_version')::int, gen_random_uuid(), jsonb_build_object(
    'classification', jsonb_build_object('code', d#>>'{classification,code}', 'name_ar', d#>>'{classification,name_ar}'),
    'topic_type', jsonb_build_object('name_ar', d#>>'{topic_type,name_ar}'),
    'version', jsonb_build_object('is_governed', (d#>>'{version,is_governed}')::boolean, 'acceptance_finality', d#>>'{version,acceptance_finality}', 'rejection_finality', d#>>'{version,rejection_finality}'),
    'workflow', jsonb_build_object('workflow_template_version_id', d#>>'{workflow_binding,workflow_template_version_id}'),
    'authoring', jsonb_build_object('scope_kind', d#>>'{authoring,scope_kind}', 'scope_ids', d#>'{authoring,scope_ids}', 'source_item_ids', sources,
      'required_attachment_count', (d#>>'{authoring,required_attachment_count}')::int, 'submission_mode', d#>>'{authoring,submission_mode}',
      'submission_instructions', coalesce(d#>>'{authoring,submission_instructions}',''), 'discussion_instructions', coalesce(d#>>'{authoring,discussion_instructions}','')),
    'schedule', jsonb_build_object('rule_type', d#>>'{schedule,rule_type}', 'rule_config', coalesce(d#>'{schedule,rule_config}','{}'::jsonb),
      'maximum_postponements', coalesce((d#>>'{schedule,maximum_postponements}')::int,0))));
  activated := api_v2.manage_topic_type_v2((saved#>>'{data,bundle_id}')::uuid, 'activate', (saved#>>'{data,lock_version}')::int, gen_random_uuid(), null);
  insert into repair_log values ('ربط ببنود اللائحة', (d#>>'{topic_type,name_ar}')||' — '||coalesce(activated#>>'{data,status}',''));
end $$;
select count(pg_temp.add_sources(bundle, items)) from link_targets where bundle is not null \gset ignore_
reset role;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. College of Medicine graduate topics, with the earlier stages completed from the college minutes.
-- ---------------------------------------------------------------------------------------------------------------
create temp table spec as select * from jsonb_array_elements(:'spec'::jsonb) t(doc);
create temp table type_versions as select tt.code, v2.id from qarar_governance.topic_type_versions_v2 v2 join qarar_governance.topic_types_v2 tt on tt.id=v2.topic_type_id
 where tt.organization_id=:'R' and v2.status='effective';
grant select on type_versions to authenticated;
\if :{?rehearsal}
insert into storage.objects(bucket_id, name, metadata)
 select 'qarar-evidence', 'topic-preparations/'||(s.doc->>'request_id')||'/'||(f->>'file_id')||'.pdf', jsonb_build_object('size', (f->>'size')::bigint, 'mimetype', 'application/pdf')
 from spec s, jsonb_array_elements(s.doc->'files') f
 where not exists (select 1 from storage.objects o where o.bucket_id='qarar-evidence' and o.name='topic-preparations/'||(s.doc->>'request_id')||'/'||(f->>'file_id')||'.pdf');
\endif
grant select on spec to authenticated;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub',:'admin_id','role','authenticated')::text, true) \gset ignore_
create or replace function pg_temp.submit_topic(t jsonb) returns void language plpgsql as $$
declare v uuid; prior jsonb; input jsonb; f jsonb; r jsonb; req uuid := (t->>'request_id')::uuid; done jsonb;
begin
  select id into v from type_versions where code=t->>'type_code';
  prior := api_v2.prepare_typed_topic_v2(v, (t->>'unit_id')::uuid)#>'{data,prior_steps}';
  input := jsonb_build_object('title', t->>'title', 'description', t->>'description', 'versionId', v, 'unitId', t->>'unit_id',
    'evidence', (select jsonb_agg(jsonb_build_object('template_step_id', prior->((e->>'step')::int-1)->>'template_step_id',
       'meeting_date', e->>'meeting_date', 'meeting_reference', e->>'meeting_reference', 'decision_type', e->>'decision_type',
       'decision_text', e->>'decision_text', 'bypass_reason', e->>'bypass_reason') order by (e->>'step')::int) from jsonb_array_elements(t->'evidence') e));
  r := api_v2.save_typed_submission_draft_v2(req, input);
  if not coalesce((r->>'ok')::boolean,false) then raise exception 'draft %: %', t->>'key', r; end if;
  if r#>'{data,result,topic_id}' is not null then insert into repair_log values ('موضوع', (t->>'title')||' — قُدّم سابقاً'); return; end if;
  for f in select * from jsonb_array_elements(t->'files') loop
    r := api_v2.register_typed_submission_file_named_v2(req, (f->>'file_id')::uuid, f->>'name', f->>'display_name',
      'topic-preparations/'||req||'/'||(f->>'file_id')||'.pdf', 'application/pdf', (f->>'size')::bigint,
      'https://qarar.prideidea.com/api/admin/typed-topics/files?submissionId='||req||'&fileId='||(f->>'file_id'), (f->>'evidence_index')::int);
    if not coalesce((r->>'ok')::boolean,false) then raise exception 'file %: %', t->>'key', r; end if;
  end loop;
  r := api_v2.submit_typed_submission_v2(req);
  if not coalesce((r->>'ok')::boolean,false) then raise exception 'submit %: %', t->>'key', r; end if;
  insert into repair_log values ('موضوع', (r#>>'{data,topic_no}')||' — '||(t->>'title'));
end $$;
select count(pg_temp.submit_topic(doc)) from spec \gset ignore_
reset role;

\echo '== result'
select step as "الخطوة", detail as "التفصيل" from repair_log;
select t.topic_no, u.name_ar as "المجلس الحالي", t.status, left(t.title_ar, 70) as "العنوان",
  (select count(*) from qarar_governance.workflow_instance_steps s join qarar_governance.workflow_instances w on w.id=s.workflow_instance_id where w.topic_id=t.id and s.status='completed') as "مراحل مكتملة"
 from qarar_topics.topics t join qarar_core.governance_units u on u.id=t.current_unit_id
 where t.typed_creation_request->>'request_id' in (select doc->>'request_id' from spec) or t.id in (select (p.result->>'topic_id')::uuid from qarar_topics.typed_submission_preparations_v2 p where p.id::text in (select doc->>'request_id' from spec))
 order by 1;
select v.version_no, v.legal_status, (select count(*) from qarar_governance.policy_items i where i.policy_version_id=v.id and i.is_active) active_items
 from qarar_governance.policy_versions v where v.policy_id=:'grad_policy' and v.legal_status in ('effective','draft');
\if :{?dry_run}
rollback;
\echo 'dry run: rolled back'
\else
commit;
\echo 'committed'
\endif
