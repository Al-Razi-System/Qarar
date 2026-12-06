-- Creating a typed topic failed with «لا تملك الصلاحية المطلوبة» for a council member whose role holds
-- topics.create but not topics.read (the admin disabled topics.read for council_member on 11 October
-- 2026). submit_typed_submission_v2 creates the topic and then reads its requirements through
-- get_topic_requirements_before_types, which asserted topics.read on the topic's unit; the whole
-- transaction rolled back. The topics row policy already lets the submitter read his own topic
-- ("topics follow submitter and explicit scoped permissions"), but seven read functions bypassed it with
-- a bare topics.read check. Owner decision (1 December 2026): a submitter always reads his own topic;
-- role permissions stay as the admin configured them.
-- qarar_topics.can_read_topic states the row policy once, and the seven functions use it.
-- Impact map: docs/engineering/impact/TOPIC_SUBMITTER_READS_OWN_TOPIC_AR.md
begin;

create function qarar_topics.can_read_topic(p_topic_id uuid)
returns boolean language sql stable security definer set search_path=pg_catalog
as $$
  select exists (
    select 1 from qarar_topics.topics t
    where t.id = p_topic_id
      and t.organization_id = qarar_iam.current_organization_id()
      and (t.submitted_by_user_id = auth.uid()
        or qarar_iam.is_system_admin()
        or qarar_iam.has_permission('topics.read', t.current_unit_id)
        or qarar_iam.has_permission('topics.review', t.current_unit_id)));
$$;
alter function qarar_topics.can_read_topic(uuid) owner to qarar_topics_executor;
revoke all on function qarar_topics.can_read_topic(uuid) from public,anon,authenticated,service_role;
grant execute on function qarar_topics.can_read_topic(uuid) to qarar_governance_executor;
insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'topics','qarar_topics',false
from pg_proc p where p.oid='qarar_topics.can_read_topic(uuid)'::regprocedure
on conflict(function_oid) do nothing;
insert into qarar_architecture.module_function_execute_allowlist(source_module,target_schema,function_name,identity_arguments,rationale)
values('governance','qarar_topics','can_read_topic','p_topic_id uuid',
  'Topic read views in governance follow the same submitter-or-permission rule as the topics row policy')
on conflict do nothing;

do $$
declare
  v_fn regprocedure;
  v_def text;
  v_new constant text := 'if not qarar_topics.can_read_topic(p_topic_id) then raise exception ''permission denied: topics.read'' using errcode=''42501''; end if;';
begin
  foreach v_fn in array array[
    'qarar_topics.get_topic_requirements_before_types(uuid)'::regprocedure,
    'qarar_topics.list_topic_attachments(uuid)'::regprocedure,
    'qarar_topics.get_topic_meeting_history(uuid)'::regprocedure,
    'qarar_topics.list_topic_regulation_references(uuid)'::regprocedure,
    'qarar_governance.get_topic_schedule_occurrences_v2(uuid)'::regprocedure,
    'qarar_governance.get_topic_workflow(uuid)'::regprocedure,
    'qarar_governance.get_topic_prior_route_request(uuid)'::regprocedure]
  loop
    v_def := pg_get_functiondef(v_fn);
    if (select count(*) from regexp_matches(v_def, 'perform qarar_iam\.assert_permission\(''topics\.read'',\w+\);', 'g')) <> 1 then
      raise exception '% changed shape; review this migration', v_fn;
    end if;
    execute regexp_replace(v_def, 'perform qarar_iam\.assert_permission\(''topics\.read'',\w+\);', v_new);
  end loop;
end
$$;

notify pgrst,'reload schema';
commit;
