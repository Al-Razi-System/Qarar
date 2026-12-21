-- Owner's request (21 December 2026, night): «أريد الـ59». Matching the graduate-council minutes no. (7) request by
-- request against the system left two, both from the College of Medicine minutes (6) of 12/12/2026: أيمن المتوكل's
-- thesis title (its college topic TOP-2026-000015 has no further route) and the preparatory-year results of batch one
-- 2025/2026 (not in the system). Submitted as graduate-council topics completing the department and college minutes
-- with a file naming them, as for the other topics submitted tonight.
-- Data: data/20261221_graduate_minutes7_medicine_remaining.json; files uploaded to storage first. -v dry_run=1, -v rehearsal=1.
\set ON_ERROR_STOP 1
\set QUIET 1
\set spec `cat /tmp/20261221_graduate_minutes7_medicine_remaining.json`
begin;
\set R '00000000-0000-0000-0000-000000000001'
select id as admin_id from qarar_iam.users where organization_id=:'R' and email='system.admin@demo.qarar.local' \gset
create temp table repair_log(step text, detail text) on commit drop;
grant all on repair_log to authenticated;
-- ---------------------------------------------------------------------------------------------------------------
-- Topics with the earlier stages completed.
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
\if :{?dry_run}
rollback;
\echo 'dry run: rolled back'
\else
commit;
\echo 'committed'
\endif
