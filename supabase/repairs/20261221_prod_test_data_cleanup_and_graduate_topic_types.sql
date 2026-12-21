-- Owner's request (21 December 2026), production, organisation 00000000-0000-0000-0000-000000000001 (جامعة الرازي):
--   1. remove all test data from production;
--   2. remove the unused duplicate category «اعتماد عنوان ومشرف للرسالة»;
--   3. prepare the graduate-studies topic types the council's minutes no. 7 need:
--      new «تعديل عنوان أو خطة رسالة علمية» and «الشؤون الأكاديمية لطالب دراسات عليا»,
--      and the submission requirements on «تعيين المشرف وإقرار عنوان الرسالة العلمية» and
--      «الموافقة على لجنة المناقشة والحكم للرسالة العلمية»;
--   4. correct two typing errors in the draft graduate-studies council regulation.
--
-- Test data removed (inventory taken on 21 December 2026 on a copy of production):
--   - the 138 organisations other than the university: left behind by automated database tests, with their
--     users, councils, roles, categories («تصنيف اختبار السياسة المعدلة»…) and audit rows; none has a meeting or a topic;
--   - their sign-in accounts, and 10 sign-in accounts @example.test that belong to no user;
--   - inside the university: topic TOP-2026-000010 «… موضوع تجريبي» (never submitted) and the six generic demo
--     accounts chair|member|rapporteur|executor|auditor|governance.admin@demo.qarar.local (no council, role or audit trace).
-- Kept on purpose: system.admin@demo.qarar.local (the administrator account in daily use) and the accounts of real
-- people that only carry a placeholder @demo.qarar.local address.
--
-- Topic types are created and edited through the same contracts the administration screen uses
-- (save_governance_bundle_draft_v2, manage_topic_type_v2), acting as the system administrator, so every check of the
-- screen applies and each change is audited and versioned.
-- Idempotent: a second run finds nothing to delete and skips topic types that already exist or already carry the text.
-- Run with psql -v dry_run=1 to see everything and roll back. Any orphaned reference left behind aborts the whole run.
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
\set R '00000000-0000-0000-0000-000000000001'
select id as admin_id from qarar_iam.users where organization_id=:'R' and email='system.admin@demo.qarar.local' \gset

-- ---------------------------------------------------------------------------------------------------------------
-- A. Topic types, as the system administrator.
-- ---------------------------------------------------------------------------------------------------------------
create temp table repair_log(step text, detail text) on commit drop;
grant all on repair_log to authenticated;
create or replace function pg_temp.bundle_of(p_code text) returns uuid language sql as $$
  select b.id from qarar_governance.governance_bundles_v2 b join qarar_governance.topic_type_versions_v2 v on v.id=b.topic_type_version_id
  join qarar_governance.topic_types_v2 t on t.id=v.topic_type_id where t.code=p_code order by b.created_at desc limit 1 $$;
create or replace function pg_temp.type_exists(p_name text) returns boolean language sql as $$
  select exists(select 1 from qarar_governance.topic_types_v2 where organization_id='00000000-0000-0000-0000-000000000001' and name_ar=p_name) $$;
select pg_temp.bundle_of('typ_2026_000042') as b042, pg_temp.bundle_of('typ_2026_000043') as b043 \gset
select not pg_temp.type_exists('تعديل عنوان أو خطة رسالة علمية') as need_amend,
       not pg_temp.type_exists('الشؤون الأكاديمية لطالب دراسات عليا') as need_affairs \gset

set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub',:'admin_id','role','authenticated')::text, true) \gset ignore_

create or replace function pg_temp.create_type(p_name text, p_workflow uuid, p_scope jsonb, p_sources jsonb, p_instructions text) returns void language plpgsql as $$
declare saved jsonb; activated jsonb;
begin
  saved := api_v2.save_governance_bundle_draft_v2(null, null, gen_random_uuid(), jsonb_build_object(
    'classification', jsonb_build_object('code','graduate_research','name_ar','دراسات عليا وبحث علمي'),
    'topic_type', jsonb_build_object('name_ar', p_name),
    'version', jsonb_build_object('is_governed',true,'acceptance_finality','advance','rejection_finality','complete'),
    'workflow', jsonb_build_object('workflow_template_version_id', p_workflow),
    'authoring', jsonb_build_object('scope_kind','classes','scope_ids',p_scope,'source_item_ids',p_sources,'required_attachment_count',0,
      'submission_mode','manual','submission_instructions',p_instructions,'discussion_instructions',''),
    'schedule', jsonb_build_object('rule_type','none','rule_config','{}'::jsonb,'maximum_postponements',0)));
  activated := api_v2.manage_topic_type_v2((saved#>>'{data,bundle_id}')::uuid, 'activate', (saved#>>'{data,lock_version}')::int, gen_random_uuid(), null);
  insert into repair_log values ('نوع موضوع جديد', p_name||' — '||coalesce(saved#>>'{data,reference_numbers,topic_type}','')||' — '||coalesce(activated#>>'{data,status}',''));
end $$;

-- Rewrites one effective topic type with new submission instructions, as a new version.
create or replace function pg_temp.set_instructions(p_bundle uuid, p_marker text, p_instructions text) returns void language plpgsql as $$
declare cur jsonb; draft jsonb; d jsonb; saved jsonb; activated jsonb;
begin
  cur := api_v2.get_governance_bundle_v2(p_bundle)->'data';
  if coalesce(cur#>>'{authoring,submission_instructions}','') like '%'||p_marker||'%' then
    insert into repair_log values ('تعليمات التقديم', cur#>>'{topic_type,name_ar}'||' — موجودة سابقاً'); return;
  end if;
  draft := api_v2.manage_topic_type_v2(p_bundle, 'begin_edit', (cur#>>'{bundle,lock_version}')::int, gen_random_uuid(), null)->'data';
  d := api_v2.get_governance_bundle_v2((draft->>'bundle_id')::uuid)->'data';
  saved := api_v2.save_governance_bundle_draft_v2((draft->>'bundle_id')::uuid, (draft->>'lock_version')::int, gen_random_uuid(), jsonb_build_object(
    'classification', jsonb_build_object('code', d#>>'{classification,code}', 'name_ar', d#>>'{classification,name_ar}'),
    'topic_type', jsonb_build_object('name_ar', d#>>'{topic_type,name_ar}'),
    'version', jsonb_build_object('is_governed', (d#>>'{version,is_governed}')::boolean, 'acceptance_finality', d#>>'{version,acceptance_finality}', 'rejection_finality', d#>>'{version,rejection_finality}'),
    'workflow', jsonb_build_object('workflow_template_version_id', d#>>'{workflow_binding,workflow_template_version_id}'),
    'authoring', jsonb_build_object('scope_kind', d#>>'{authoring,scope_kind}', 'scope_ids', d#>'{authoring,scope_ids}',
      'source_item_ids', coalesce((select jsonb_agg(s->'id') from jsonb_array_elements(d#>'{authoring,source_items}') s), '[]'::jsonb),
      'required_attachment_count', (d#>>'{authoring,required_attachment_count}')::int, 'submission_mode', d#>>'{authoring,submission_mode}',
      'submission_instructions', p_instructions, 'discussion_instructions', coalesce(d#>>'{authoring,discussion_instructions}','')),
    'schedule', jsonb_build_object('rule_type', d#>>'{schedule,rule_type}', 'rule_config', coalesce(d#>'{schedule,rule_config}','{}'::jsonb),
      'maximum_postponements', coalesce((d#>>'{schedule,maximum_postponements}')::int,0))));
  activated := api_v2.manage_topic_type_v2((saved#>>'{data,bundle_id}')::uuid, 'activate', (saved#>>'{data,lock_version}')::int, gen_random_uuid(), null);
  insert into repair_log values ('تعليمات التقديم', (d#>>'{topic_type,name_ar}')||' — '||coalesce(activated#>>'{data,status}',''));
end $$;

\if :need_amend
select pg_temp.create_type('تعديل عنوان أو خطة رسالة علمية', 'f105714a-3f48-4be4-8417-71d3bf41229f',
  '["10000000-0000-0000-0000-000000000103","10000000-0000-0000-0000-000000000102"]', '["96b4f51f-5f83-4598-8675-7c4a0fb32a7c"]',
  'اذكر اسم الطالب وتخصصه، والعنوان المسجّل سابقاً مع تاريخ تسجيله ورقم القرار، والعنوان والخطة بعد التعديل، وسبب التعديل، ولجنة الإشراف.') \gset ignore_
\endif
\if :need_affairs
select pg_temp.create_type('الشؤون الأكاديمية لطالب دراسات عليا', '4e8442d3-b1a0-49d7-bd84-4bd65864672f',
  '["10000000-0000-0000-0000-000000000103","10000000-0000-0000-0000-000000000102"]', '["b42554f7-3fbf-47e0-9dfe-afdccaf93bd3"]',
  'اذكر اسم الطالب وتخصصه ودفعته، ونوع الطلب (إضافة مقررات، تأجيل، انسحاب، مدّ المدة أو غيرها)، وسنده من مذكرة أو قرار.') \gset ignore_
\endif
select pg_temp.set_instructions(:'b042', 'نصاب الإشراف',
  E'يُقدَّم موضوع لكل طالب، ويُجمع طلاب برنامج مجموعة هائل سعيد أنعم في موضوع واحد.\n'
  'اذكر: اسم الطالب وتخصصه، وعنوان الرسالة بالعربية والإنجليزية، واسم المشرف وتخصصه ونصاب الإشراف الحالي لديه.\n'
  'نبّه إذا كان المشرف متجاوزاً نصاب الإشراف، أو من تخصص غير تخصص الرسالة.') \gset ignore_
select pg_temp.set_instructions(:'b043', 'شهادة الكفاءة',
  E'اذكر اسم الطالب وتخصصه، وعنوان الرسالة وتاريخ تسجيله، وتشكيل اللجنة: المناقش الخارجي وجامعته، والمناقش الداخلي، والمشرف.\n'
  'أرفق ما يثبت استيفاء إجراءات المناقشة: شهادة الكفاءة، وتعميد شهادة البكالوريوس، وعقد السمنار قبل المناقشة.') \gset ignore_
reset role;

-- ---------------------------------------------------------------------------------------------------------------
-- B. What to delete.
-- ---------------------------------------------------------------------------------------------------------------
create temp table test_orgs as select id from qarar_core.organizations where id <> :'R';
create temp table doomed(tbl regclass, id uuid, primary key(tbl,id));
insert into doomed select 'qarar_topics.topics', id from qarar_topics.topics where organization_id=:'R' and topic_no='TOP-2026-000010' and title_ar like '%موضوع تجريبي%';
insert into doomed select 'qarar_iam.users', id from qarar_iam.users where organization_id=:'R'
  and email ~ '^(chair|member|rapporteur|executor|auditor|governance\.admin)@demo\.qarar\.local$';
insert into doomed select 'qarar_topics.topic_categories', c.id from qarar_topics.topic_categories c where c.organization_id=:'R'
  and c.name_ar='اعتماد عنوان ومشرف للرسالة'
  and not exists (select 1 from qarar_topics.topics t where t.category_id=c.id)
  and not exists (select 1 from qarar_topics.topic_type_category_links l where l.category_id=c.id)
  and not exists (select 1 from qarar_governance.policy_items i where i.topic_category_id=c.id);
-- Everything that hangs off those rows inside the university, through every foreign key.
do $$ declare r record; added bigint; quiet int := 0; begin
  loop
    added := 0;
    for r in select c.conrelid::regclass child, a.attname col, c.confrelid::regclass parent
      from pg_constraint c join pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
      where c.contype='f' and c.confrelid in (select distinct tbl from doomed)
        and (select attname from pg_attribute where attrelid=c.confrelid and attnum=c.confkey[1])='id'
        and exists (select 1 from pg_attribute where attrelid=c.conrelid and attname='id' and not attisdropped)
        and c.conrelid::regclass::text not in ('qarar_audit.audit_logs')
    loop
      execute format('insert into doomed select %L::regclass, x.id from %s x where x.%I in (select id from doomed where tbl=%L::regclass) on conflict do nothing', r.child, r.child, r.col, r.parent);
      get diagnostics added = row_count;
      if added > 0 then quiet := 0; end if;
    end loop;
    quiet := quiet + 1;
    exit when quiet >= 2;
  end loop;
end $$;
create temp table doomed_auth as
  select u.id from qarar_iam.users u where u.organization_id in (select id from test_orgs)
  union select id from doomed where tbl='qarar_iam.users'::regclass
  union select a.id from auth.users a where a.email like '%@example.test' and not exists (select 1 from qarar_iam.users u where u.id=a.id);

\echo '== inside the university'
select tbl::text as "الجدول", count(*) as "الصفوف" from doomed group by 1 order by 1;
\echo '== test organisations'
select count(*) as "مؤسسات اختبار" from test_orgs;
select count(*) as "حسابات دخول ستُحذف" from auth.users where id in (select id from doomed_auth);

-- ---------------------------------------------------------------------------------------------------------------
-- C. Delete.
-- ---------------------------------------------------------------------------------------------------------------
set local session_replication_role = replica;
do $$ declare r record; n bigint; begin
  -- rows of the test organisations, in every module table
  for r in select c.table_schema s, c.table_name t from information_schema.columns c join information_schema.tables tb using (table_schema, table_name)
    where tb.table_type='BASE TABLE' and c.column_name='organization_id' and c.table_schema like 'qarar\_%'
  loop
    execute format('delete from %I.%I where organization_id in (select id from test_orgs)', r.s, r.t);
    get diagnostics n = row_count;
    if n > 0 then insert into repair_log values ('مؤسسات الاختبار', r.s||'.'||r.t||' = '||n); end if;
  end loop;
  delete from qarar_core.organizations where id in (select id from test_orgs);
  -- rows without an id column that point at a doomed university row
  for r in select c.conrelid::regclass child, a.attname col, c.confrelid::regclass parent
    from pg_constraint c join pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
    where c.contype='f' and c.confrelid in (select distinct tbl from doomed)
      and not exists (select 1 from pg_attribute where attrelid=c.conrelid and attname='id' and not attisdropped)
  loop
    execute format('delete from %s where %I in (select id from doomed where tbl=%L::regclass)', r.child, r.col, r.parent);
  end loop;
  for r in select distinct tbl from doomed loop
    execute format('delete from %s where id in (select id from doomed where tbl=%L::regclass)', r.tbl, r.tbl);
    get diagnostics n = row_count;
    insert into repair_log values ('داخل الجامعة', r.tbl::text||' = '||n);
  end loop;
  delete from qarar_governance.notification_outbox o where o.aggregate_id in (select id from doomed);
  delete from qarar_governance.user_notifications n2 where n2.source_id in (select id from doomed);
end $$;
set local session_replication_role = origin;
-- Sign-in accounts: deleted with triggers on, so Supabase's own cascades remove their sessions, tokens and factors.
with gone as (delete from auth.users where id in (select id from doomed_auth) returning id)
insert into repair_log select 'حسابات الدخول', count(*)::text from gone;

-- D. Typing errors in the draft graduate-studies council regulation (draft versions only; effective text is never touched).
update qarar_governance.policy_items i set title_ar = replace(title_ar, 'عتماد لجان', 'اعتماد لجان'), updated_at = clock_timestamp()
  where organization_id=:'R' and item_code='ART-2026-000100' and title_ar like 'عتماد%'
    and policy_version_id in (select id from qarar_governance.policy_versions where legal_status='draft');
update qarar_governance.policy_items i set title_ar = replace(title_ar, 'ا لتقويم', 'التقويم'),
    official_text = replace(official_text, 'ا لتقويم', 'التقويم'), body_text = replace(body_text, 'ا لتقويم', 'التقويم'), updated_at = clock_timestamp()
  where organization_id=:'R' and item_code='ART-2026-000101' and (title_ar like '%ا لتقويم%' or official_text like '%ا لتقويم%' or body_text like '%ا لتقويم%')
    and policy_version_id in (select id from qarar_governance.policy_versions where legal_status='draft');

-- E. No reference may point at a deleted row, anywhere.
do $$ declare r record; n bigint; bad text := ''; begin
  for r in select c.conname, c.conrelid::regclass child, c.confrelid::regclass parent,
      (select string_agg(format('x.%I', a.attname), ',' order by k.ord) from unnest(c.conkey) with ordinality k(attnum, ord) join pg_attribute a on a.attrelid=c.conrelid and a.attnum=k.attnum) cc,
      (select string_agg(format('y.%I', a.attname), ',' order by k.ord) from unnest(c.confkey) with ordinality k(attnum, ord) join pg_attribute a on a.attrelid=c.confrelid and a.attnum=k.attnum) pc,
      (select string_agg(format('x.%I is not null', a.attname), ' and ') from unnest(c.conkey) k(attnum) join pg_attribute a on a.attrelid=c.conrelid and a.attnum=k.attnum) nn
    from pg_constraint c join pg_namespace s on s.oid=(select relnamespace from pg_class where oid=c.conrelid)
    where c.contype='f' and (s.nspname like 'qarar\_%' or s.nspname in ('auth','storage'))
  loop
    execute format('select count(*) from %s x where %s and not exists (select 1 from %s y where (%s)=(%s))', r.child, r.nn, r.parent, r.pc, r.cc) into n;
    if n > 0 then bad := bad || format('%s (%s rows) ', r.conname, n); end if;
  end loop;
  if bad <> '' then raise exception 'orphaned references after cleanup: %', bad; end if;
end $$;

select qarar_audit.append_audit_log(:'R', 'maintenance.test_data.removed', 'organizations', :'R'::uuid,
  jsonb_build_object('repair', '20261221_prod_test_data_cleanup_and_graduate_topic_types', 'requested_by', 'owner',
    'summary', (select jsonb_agg(jsonb_build_object('step', step, 'detail', detail)) from repair_log))) \gset ignore_

\echo '== result'
select step as "الخطوة", detail as "التفصيل" from repair_log;
select count(*) as "المؤسسات المتبقية" from qarar_core.organizations;
\if :{?dry_run}
rollback;
\echo 'dry run: rolled back'
\else
commit;
\echo 'committed'
\endif
