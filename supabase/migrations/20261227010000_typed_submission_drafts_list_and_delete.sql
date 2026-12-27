-- A submitter's topic drafts (production, 27 December 2026).
--
-- 1. Deleting a saved attachment from a draft never worked: delete_my_typed_submission_file_v2 runs as
--    qarar_topics_executor, which had no DELETE privilege on the files table. The form locks the council and the
--    classification while a draft has saved files and tells the submitter to delete them first, so they were stuck.
-- 2. A draft was reachable only through an id kept in one browser. The submitter can now list and delete their own
--    drafts from any device. Both act only on the caller's own drafts that were never submitted.
begin;

-- The function also locked the file row, which needs UPDATE. The draft row above it is already locked and every writer
-- of its files takes that lock first, so the second lock goes instead of a wider privilege.
create or replace function qarar_topics.delete_my_typed_submission_file_v2(p_request_id uuid, p_file_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog'
as $function$
declare preparation qarar_topics.typed_submission_preparations_v2%rowtype; file qarar_topics.typed_submission_files_v2%rowtype;
begin
  select * into preparation from qarar_topics.typed_submission_preparations_v2
   where id=p_request_id and organization_id=qarar_iam.current_organization_id() and actor_user_id=auth.uid() for update;
  if preparation.id is null or preparation.result is not null then raise exception using errcode='42501',message='لا يمكن تعديل مرفقات هذه المسودة'; end if;
  select * into file from qarar_topics.typed_submission_files_v2 where id=p_file_id and preparation_id=p_request_id and organization_id=preparation.organization_id;
  if file.id is null then raise exception using errcode='P0002',message='المرفق غير موجود'; end if;
  delete from qarar_topics.typed_submission_files_v2 where id=file.id;
  perform qarar_audit.append_audit_log(preparation.organization_id,'topics.draft.file.deleted','typed_submission_files_v2',file.id,jsonb_build_object('preparation_id',p_request_id));
  return jsonb_build_object('id',file.id,'path',file.storage_path);
end $function$;

grant delete on qarar_topics.typed_submission_files_v2, qarar_topics.typed_submission_preparations_v2 to qarar_topics_executor;

create function qarar_topics.list_my_typed_submission_drafts_v2()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog
as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_user uuid := auth.uid();
begin
  if v_org is null or v_user is null then
    raise exception using errcode = '42501', message = 'سجّل الدخول لعرض مسوداتك';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('request_id', d.id, 'title', d.title, 'unit_name_ar', d.unit_name_ar,
      'file_count', d.file_count, 'updated_at', d.updated_at) order by d.updated_at desc, d.id)
    from (
      select p.id, p.input->>'title' as title, u.name_ar as unit_name_ar, p.updated_at,
        (select count(*) from qarar_topics.typed_submission_files_v2 f
          where f.preparation_id = p.id and f.organization_id = p.organization_id) as file_count
      from qarar_topics.typed_submission_preparations_v2 p
      left join qarar_core.governance_units u on u.id::text = p.input->>'unitId' and u.organization_id = p.organization_id
      where p.organization_id = v_org and p.actor_user_id = v_user and p.result is null
      order by p.updated_at desc, p.id
      limit 50
    ) d), '[]'::jsonb);
end;
$$;

-- Returns the storage paths, so the caller can remove the stored objects after the records are gone.
create function qarar_topics.delete_my_typed_submission_draft_v2(p_request_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog
as $$
declare
  v_preparation qarar_topics.typed_submission_preparations_v2%rowtype;
  v_paths jsonb;
begin
  select * into v_preparation from qarar_topics.typed_submission_preparations_v2
  where id = p_request_id and organization_id = qarar_iam.current_organization_id() and actor_user_id = auth.uid()
  for update;
  if v_preparation.id is null then raise exception using errcode = 'P0002', message = 'المسودة غير موجودة'; end if;
  if v_preparation.result is not null then
    raise exception using errcode = '55000', message = 'قُدِّم هذا الموضوع ولا يمكن حذفه من المسودات';
  end if;
  with removed as (
    delete from qarar_topics.typed_submission_files_v2
    where preparation_id = v_preparation.id and organization_id = v_preparation.organization_id
    returning storage_path
  ) select coalesce(jsonb_agg(storage_path), '[]'::jsonb) into v_paths from removed;
  delete from qarar_topics.typed_submission_preparations_v2 where id = v_preparation.id;
  perform qarar_audit.append_audit_log(v_preparation.organization_id, 'topics.draft.deleted', 'typed_submission_preparations_v2',
    v_preparation.id, jsonb_build_object('file_count', jsonb_array_length(v_paths)));
  return jsonb_build_object('request_id', v_preparation.id, 'paths', v_paths);
end;
$$;

create function api_v2.list_my_typed_submission_drafts_v2()
returns jsonb language plpgsql security definer set search_path = pg_catalog
as $$
declare trace uuid := gen_random_uuid(); result jsonb; state text; message text;
begin
  result := qarar_topics.list_my_typed_submission_drafts_v2();
  return jsonb_build_object('ok', true, 'data', result, 'trace_id', trace);
exception when others then
  get stacked diagnostics state = returned_sqlstate, message = message_text;
  return api_v2.governance_error_envelope(state, message, trace);
end;
$$;
create function api_v2.delete_my_typed_submission_draft_v2(p_request_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog
as $$
declare trace uuid := gen_random_uuid(); result jsonb; state text; message text;
begin
  result := qarar_topics.delete_my_typed_submission_draft_v2($1);
  return jsonb_build_object('ok', true, 'data', result, 'trace_id', trace);
exception when others then
  get stacked diagnostics state = returned_sqlstate, message = message_text;
  return api_v2.governance_error_envelope(state, message, trace);
end;
$$;

do $owners$
declare f text;
begin
  foreach f in array array['list_my_typed_submission_drafts_v2()', 'delete_my_typed_submission_draft_v2(uuid)'] loop
    execute format('alter function qarar_topics.%s owner to qarar_topics_executor', f);
    execute format('revoke all on function qarar_topics.%s from public, anon, authenticated, service_role', f);
    execute format('grant execute on function qarar_topics.%s to qarar_api_executor', f);
    execute format('alter function api_v2.%s owner to qarar_api_executor', f);
    execute format('revoke all on function api_v2.%s from public, anon, service_role', f);
    execute format('grant execute on function api_v2.%s to authenticated', f);
  end loop;
end
$owners$;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'topics','qarar_topics',false from pg_proc p
where p.oid in ('qarar_topics.list_my_typed_submission_drafts_v2()'::regprocedure, 'qarar_topics.delete_my_typed_submission_draft_v2(uuid)'::regprocedure)
on conflict(function_oid) do nothing;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience) values
('v2','list_my_typed_submission_drafts_v2','qarar_topics','list_my_typed_submission_drafts_v2','','topics','authenticated'),
('v2','delete_my_typed_submission_draft_v2','qarar_topics','delete_my_typed_submission_draft_v2','p_request_id uuid','topics','authenticated')
on conflict(api_version,contract_name,identity_arguments) do nothing;

notify pgrst,'reload schema';
commit;
