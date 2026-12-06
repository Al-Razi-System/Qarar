-- إعادة تهيئة البيانات التشغيلية (تنظيف يدوي مرة واحدة، ليس ترحيلاً).
-- يبقى: المستخدمون والأدوار والصلاحيات والمجالس والمنظمة ومعاجم النظام، ومجموعة «مجلس الجامعة» أدناه.
-- يُحذف: الاجتماعات والمواضيع والقرارات والتكليفات والتصويت والمحاضر والحضور والإشعارات
--        وسجل التدقيق وخطط وأنواع الاجتماعات، وكل اللوائح والأنواع والمسارات خارج المجموعة المحفوظة.
-- التنفيذ:  psql -v commit=0 -f ...   (تجريبي: يطبع الأعداد ثم يتراجع)
--           psql -v commit=1 -f ...   (تثبيت)
-- التشغيل بصلاحية supabase_admin. آمن للإعادة: لا يُحدث شيئاً إن كانت البيانات قد نُظّفت.
\set ON_ERROR_STOP on
begin;
set local session_replication_role = replica;  -- الحماية من الحذف (draft guards, append-only) لا تنطبق على التهيئة؛ التكامل يُتحقق منه في النهاية.

create temp table keep_ids (kind text, id uuid) on commit drop;
insert into keep_ids values
  ('policy',   'ff09de16-55ae-47be-b6ef-2a3739cea648'),          -- لائحة مجلس الجامعة
  ('type',     '56f381ea-e699-445c-8988-6d238b9f9140'),          -- رسم السياسة العامة للجامعة
  ('type',     '6b93aaf1-6171-43b5-a334-14eed2eba917'),          -- التقرير الشهري للكليات
  ('template', 'aafd08a3-4cbc-431c-b34f-3213516887d8'),
  ('template', 'b970618f-0e3b-4e66-82f1-abb097b60fb8'),
  ('template', '3407ce37-6ffc-421f-86d0-bf6bd657fc34'),
  ('template', '72fe7466-b673-42c2-8842-f7cb98d571f1'),
  ('template', '22bc075a-9d4c-4b0b-b9c8-f1c5ad74245f');

-- مجموعة الإبقاء مشتقة من البذور بالإغلاق عبر العلاقات الفعلية.
create temp table keep_type_versions on commit drop as
  select id from qarar_governance.topic_type_versions_v2 where topic_type_id in (select id from keep_ids where kind='type');
create temp table keep_policy_versions on commit drop as
  select id from qarar_governance.policy_versions where policy_id in (select id from keep_ids where kind='policy');
create temp table keep_template_versions on commit drop as
  select id from qarar_governance.workflow_template_versions where workflow_template_id in (select id from keep_ids where kind='template')
  union select workflow_template_version_id from qarar_governance.topic_type_workflow_bindings_v2 where topic_type_version_id in (select id from keep_type_versions)
  union select source_layout_version_id from qarar_governance.topic_type_workflow_bindings_v2 where topic_type_version_id in (select id from keep_type_versions) and source_layout_version_id is not null
  union select workflow_template_version_id from qarar_governance.policy_items where policy_version_id in (select id from keep_policy_versions) and workflow_template_version_id is not null;
create temp table keep_templates on commit drop as
  select workflow_template_id id from qarar_governance.workflow_template_versions where id in (select id from keep_template_versions);
create temp table keep_authorities on commit drop as
  select legal_authority_id id from qarar_governance.topic_type_authorities_v2 where topic_type_version_id in (select id from keep_type_versions);
create temp table keep_classifications on commit drop as
  with recursive c as (
    select id, parent_id from qarar_governance.topic_classifications_v2
     where id in (select classification_id from qarar_governance.topic_type_versions_v2 where id in (select id from keep_type_versions) and classification_id is not null)
    union select p.id, p.parent_id from qarar_governance.topic_classifications_v2 p join c on p.id = c.parent_id)
  select id from c;
create temp table keep_bundles on commit drop as
  select id from qarar_governance.governance_bundles_v2 where topic_type_version_id in (select id from keep_type_versions);

-- أعداد قبل التنفيذ
create temp table report (t text, before_n bigint, after_n bigint) on commit drop;
do $$ declare r record; n bigint; begin
  for r in select schemaname||'.'||relname as t from pg_stat_user_tables where schemaname like 'qarar_%' loop
    execute format('select count(*) from %s', r.t) into n;
    insert into report values (r.t, n, null);
  end loop;
end $$;

-- 1) جداول تُفرَّغ بالكامل (كل ما هو تشغيلي)
do $$ declare t text; begin
  foreach t in array array[
    'qarar_attendance.attendance_events','qarar_attendance.attendance_history','qarar_attendance.attendance_records',
    'qarar_attendance.meeting_checkin_sessions','qarar_attendance.meeting_session_openings','qarar_attendance.quorum_snapshots',
    'qarar_audit.audit_logs',
    'qarar_decisions.decision_notes','qarar_decisions.decision_status_history','qarar_decisions.decision_types','qarar_decisions.decisions',
    'qarar_execution.action_evidence','qarar_execution.action_item_events','qarar_execution.action_items','qarar_execution.escalations','qarar_execution.follow_up_records',
    'qarar_governance.corrected_document_signatures','qarar_governance.corrected_document_versions','qarar_governance.governance_alerts',
    'qarar_governance.governance_compliance_events','qarar_governance.governance_exceptions','qarar_governance.meeting_policies_v2',
    'qarar_governance.notification_deliveries','qarar_governance.notification_delivery_attempts','qarar_governance.notification_outbox','qarar_governance.user_notifications',
    'qarar_governance.oversight_violations','qarar_governance.regulation_match_decisions','qarar_governance.regulation_library_commands_v2',
    'qarar_governance.topic_correction_locations','qarar_governance.topic_correction_requests','qarar_governance.topic_correction_stations',
    'qarar_governance.topic_custom_route_draft_steps','qarar_governance.topic_custom_route_drafts',
    'qarar_governance.topic_prior_route_evidence_attachments','qarar_governance.topic_prior_route_requests','qarar_governance.topic_prior_route_step_evidence',
    'qarar_governance.topic_regulation_references','qarar_governance.topic_schedule_occurrences_v2','qarar_governance.topic_governance_mappings',
    'qarar_governance.workflow_instance_steps','qarar_governance.workflow_instances','qarar_governance.workflow_step_cycles',
    'qarar_governance.policy_attachments','qarar_governance.policy_item_roles','qarar_governance.policy_item_scope_overrides','qarar_governance.policy_references',
    'qarar_governance.policy_rules','qarar_governance.policy_scope_assignments','qarar_governance.rule_actions','qarar_governance.rule_authorities',
    'qarar_governance.rule_conditions','qarar_governance.rule_requirements','qarar_governance.rule_workflow_bindings','qarar_governance.oversight_rules',
    'qarar_meetings.agenda_item_download_settings','qarar_meetings.agenda_item_referrals','qarar_meetings.agenda_item_timers','qarar_meetings.agenda_items',
    'qarar_meetings.council_meeting_plans_v2','qarar_meetings.meeting_assignment_batches','qarar_meetings.meeting_assignment_targets','qarar_meetings.meeting_assignments',
    'qarar_meetings.meeting_broadcasts','qarar_meetings.meeting_number_counters','qarar_meetings.meeting_series','qarar_meetings.meeting_series_occurrences',
    'qarar_meetings.meeting_settings','qarar_meetings.meeting_status_history','qarar_meetings.meeting_types','qarar_meetings.meetings',
    'qarar_minutes.meeting_minutes','qarar_minutes.minute_approvals',
    'qarar_topics.topic_attachments','qarar_topics.topic_number_counters','qarar_topics.topic_referrals','qarar_topics.topic_requirement_fulfillments',
    'qarar_topics.topic_status_history','qarar_topics.typed_submission_files_v2','qarar_topics.typed_submission_preparations_v2','qarar_topics.topics',
    'qarar_voting.rejected_vote_resolutions','qarar_voting.votes','qarar_voting.voting_eligible_members','qarar_voting.voting_rounds'
  ] loop
    if to_regclass(t) is not null then execute format('delete from %s', t); end if;
  end loop;
end $$;

-- 2) جداول تُنقّى مع الإبقاء على مجموعة مجلس الجامعة
delete from qarar_governance.governance_bundle_reviews_v2 where bundle_id not in (select id from keep_bundles);
delete from qarar_governance.governance_bundle_command_receipts_v2 where bundle_id not in (select id from keep_bundles);
delete from qarar_governance.governance_bundles_v2 where id not in (select id from keep_bundles);
delete from qarar_governance.topic_type_authorities_v2 where topic_type_version_id not in (select id from keep_type_versions);
delete from qarar_governance.topic_type_workflow_bindings_v2 where topic_type_version_id not in (select id from keep_type_versions);
delete from qarar_governance.topic_schedule_policies_v2 where topic_type_version_id not in (select id from keep_type_versions);
delete from qarar_governance.topic_type_origin_scopes_v2 where topic_type_version_id not in (select id from keep_type_versions);
delete from qarar_governance.topic_type_authoring_profiles_v2 where topic_type_version_id not in (select id from keep_type_versions);
delete from qarar_topics.topic_type_category_links where topic_type_id not in (select id from keep_ids where kind='type');
delete from qarar_governance.topic_type_versions_v2 where id not in (select id from keep_type_versions);
delete from qarar_governance.topic_types_v2 where id not in (select id from keep_ids where kind='type');
delete from qarar_governance.legal_authorities_v2 where id not in (select id from keep_authorities);
delete from qarar_governance.topic_classifications_v2 where id not in (select id from keep_classifications);
delete from qarar_governance.policy_items where policy_version_id not in (select id from keep_policy_versions);
delete from qarar_governance.policy_versions where id not in (select id from keep_policy_versions);
delete from qarar_governance.policies where id not in (select id from keep_ids where kind='policy');
delete from qarar_governance.workflow_template_transitions where workflow_template_version_id not in (select id from keep_template_versions);
delete from qarar_governance.workflow_template_steps where workflow_template_version_id not in (select id from keep_template_versions);
delete from qarar_governance.workflow_template_versions where id not in (select id from keep_template_versions);
delete from qarar_governance.workflow_templates where id not in (select id from keep_templates);

-- 4) فحص التكامل: لا مفتاح أجنبي معلّق بعد الحذف (التحقق الفعلي لكل علاقة).
do $$ declare r record; n bigint; bad int := 0; begin
  for r in
    select con.conname, c.oid::regclass as child, p.oid::regclass as parent,
           (select string_agg(format('c.%I', a.attname), ',' order by k.ord) from unnest(con.conkey) with ordinality k(attnum, ord) join pg_attribute a on a.attrelid = con.conrelid and a.attnum = k.attnum) as ccols,
           (select string_agg(format('p.%I', a.attname), ',' order by k.ord) from unnest(con.confkey) with ordinality k(attnum, ord) join pg_attribute a on a.attrelid = con.confrelid and a.attnum = k.attnum) as pcols,
           (select string_agg(format('c.%I = p.%I', ca.attname, pa.attname), ' and ' order by k.ord)
              from unnest(con.conkey, con.confkey) with ordinality k(ck, pk, ord)
              join pg_attribute ca on ca.attrelid = con.conrelid and ca.attnum = k.ck
              join pg_attribute pa on pa.attrelid = con.confrelid and pa.attnum = k.pk) as joincond,
           (select string_agg(format('c.%I is not null', a.attname), ' and ') from unnest(con.conkey) k(attnum) join pg_attribute a on a.attrelid = con.conrelid and a.attnum = k.attnum) as notnull
      from pg_constraint con join pg_class c on c.oid = con.conrelid join pg_namespace cn on cn.oid = c.relnamespace
      join pg_class p on p.oid = con.confrelid join pg_namespace pn on pn.oid = p.relnamespace
     where con.contype = 'f' and cn.nspname like 'qarar_%' and pn.nspname like 'qarar_%'
  loop
    execute format('select count(*) from %s c where %s and not exists (select 1 from %s p where %s)', r.child, r.notnull, r.parent, r.joincond) into n;
    if n > 0 then bad := bad + 1; raise warning 'orphan: % -> % (%): % rows', r.child, r.parent, r.conname, n; end if;
  end loop;
  if bad > 0 then raise exception 'تحقق التكامل فشل: % علاقة معلّقة', bad; end if;
end $$;

-- 5) الأعداد بعد التنفيذ
do $$ declare r record; n bigint; begin
  for r in select t from report loop
    execute format('select count(*) from %s', r.t) into n;
    update report set after_n = n where t = r.t;
  end loop;
end $$;
select t, before_n, after_n from report where before_n <> after_n or t in ('qarar_iam.users','qarar_core.governance_units') order by t;

select case when :commit = 1 then 'commit' else 'rollback' end as outcome \gset
:outcome;
