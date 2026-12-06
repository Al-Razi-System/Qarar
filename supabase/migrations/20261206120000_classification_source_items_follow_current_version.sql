-- A classification keeps pointing at the regulation item version it was authored against. Each time the
-- regulation is amended the item gets a new row with the same item_code in the new effective version, so the
-- stored selection became stale: the editor counted it as "selected" while the list (effective items only)
-- never showed it, and saving was refused ("choose an active item from an effective regulation").
-- A selection now resolves to the same item (same document, same item_code) in the currently effective version.
begin;

create function qarar_governance.current_policy_item_v2(p_item_id uuid, p_organization_id uuid)
returns uuid language sql stable security definer set search_path = pg_catalog as $$
  select coalesce((
    select cur.id
    from qarar_governance.policy_items old_item
    join qarar_governance.policy_versions old_version on old_version.id = old_item.policy_version_id and old_version.organization_id = old_item.organization_id
    join qarar_governance.policy_versions cur_version on cur_version.policy_id = old_version.policy_id and cur_version.organization_id = old_version.organization_id
      and cur_version.legal_status = 'effective' and cur_version.effective_from <= current_date
      and (cur_version.effective_to is null or cur_version.effective_to >= current_date)
    join qarar_governance.policy_items cur on cur.policy_version_id = cur_version.id and cur.organization_id = cur_version.organization_id
      and cur.item_code = old_item.item_code and cur.is_active
    where old_item.id = p_item_id and old_item.organization_id = p_organization_id
    order by cur_version.version_no desc limit 1
  ), p_item_id)
$$;
alter function qarar_governance.current_policy_item_v2(uuid, uuid) owner to qarar_governance_executor;
revoke all on function qarar_governance.current_policy_item_v2(uuid, uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION qarar_governance.save_governance_bundle_requirements_v2(p_bundle_id uuid, p_expected_lock_version integer, p_client_request_id uuid, p_bundle jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare o uuid:=qarar_iam.current_organization_id(); actor uuid:=auth.uid(); settings jsonb:=p_bundle->'authoring'; fp text; receipt qarar_governance.governance_bundle_command_receipts_v2%rowtype; result jsonb; vid uuid; target uuid; item record; authority uuid; count_required integer; mode text; scope text; rule text; config jsonb;
begin
 perform qarar_iam.assert_permission('governance.model.edit',null);
 if settings is null then return qarar_governance.save_governance_bundle_identity_v2(p_bundle_id,p_expected_lock_version,p_client_request_id,p_bundle); end if;
 if o is null or actor is null or p_client_request_id is null then raise exception using errcode='22023',message='تعذر تحديد سياق حفظ التصنيف'; end if;
 fp:=encode(sha256(convert_to(coalesce(p_bundle_id::text,'new')||':'||coalesce(p_expected_lock_version::text,'new')||':'||p_bundle::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended(o::text||':'||actor::text||':'||p_client_request_id::text,0));
 select * into receipt from qarar_governance.governance_bundle_command_receipts_v2 where organization_id=o and actor_user_id=actor and command_name='save_governance_bundle_draft_v2' and client_request_id=p_client_request_id;
 if receipt.id is not null then
  if receipt.request_fingerprint<>fp then raise exception using errcode='PT409',message='استُخدم مفتاح التكرار نفسه لطلب مختلف'; end if;
  return receipt.response_payload||jsonb_build_object('idempotent_replay',true);
 end if;
 scope:=settings->>'scope_kind'; mode:=settings->>'submission_mode';
 if jsonb_typeof(settings) is distinct from 'object' or scope is null or scope not in ('route','councils','classes') or mode is null or mode not in ('manual','automatic_agenda')
 or jsonb_typeof(settings->'scope_ids') is distinct from 'array' or jsonb_typeof(settings->'source_item_ids') is distinct from 'array'
 or coalesce(settings->>'required_attachment_count','')!~'^\d{1,2}$'
 or exists(select 1 from jsonb_object_keys(settings) k where k not in ('scope_kind','scope_ids','source_item_ids','required_attachment_count','submission_mode','submission_instructions','discussion_instructions')) then
  raise exception using errcode='22023',message='راجع نطاق التصنيف وأسانيده ومتطلبات المرفقات'; end if;
 if exists(select 1 from jsonb_each(settings) e where e.key in ('submission_instructions','discussion_instructions') and (jsonb_typeof(e.value) <> 'string' or char_length(e.value #>> '{}')>10000)) then
 raise exception using errcode='22023',message='التعليمات يجب أن تكون نصًا لا يتجاوز 10000 حرف لكل قسم'; end if;
 count_required:=(settings->>'required_attachment_count')::integer;
 if count_required>50 or jsonb_array_length(settings->'scope_ids')>100 or jsonb_array_length(settings->'source_item_ids')>100
 or (scope='route' and jsonb_array_length(settings->'scope_ids')<>0) or (scope<>'route' and jsonb_array_length(settings->'scope_ids')=0) then
 raise exception using errcode='22023',message='حدد النطاق المطلوب وعددًا صحيحًا للمرفقات'; end if;
 if (select count(distinct x) from jsonb_array_elements_text(settings->'scope_ids') x)<>jsonb_array_length(settings->'scope_ids') or (select count(distinct x) from jsonb_array_elements_text(settings->'source_item_ids') x)<>jsonb_array_length(settings->'source_item_ids') then raise exception using errcode='22023',message='لا تكرر المجلس أو البند في التصنيف'; end if;
 rule:=p_bundle->'schedule'->>'rule_type'; config:=p_bundle->'schedule'->'rule_config';
 perform qarar_governance.topic_schedule_window_v2(rule,config,current_date);
 result:=qarar_governance.save_governance_bundle_identity_v2(p_bundle_id,p_expected_lock_version,p_client_request_id,p_bundle-'authoring');
 select topic_type_version_id into vid from qarar_governance.governance_bundles_v2 where id=(result->>'bundle_id')::uuid and organization_id=o;
 insert into qarar_governance.topic_type_authoring_profiles_v2(topic_type_version_id,organization_id,scope_kind,required_attachment_count,submission_mode,submission_instructions,discussion_instructions)
 values(vid,o,scope,count_required,mode,btrim(coalesce(settings->>'submission_instructions','')),btrim(coalesce(settings->>'discussion_instructions','')))
 on conflict(topic_type_version_id) do update set scope_kind=excluded.scope_kind,required_attachment_count=excluded.required_attachment_count,submission_mode=excluded.submission_mode,
 submission_instructions=case when settings ? 'submission_instructions' then excluded.submission_instructions else qarar_governance.topic_type_authoring_profiles_v2.submission_instructions end,
 discussion_instructions=case when settings ? 'discussion_instructions' then excluded.discussion_instructions else qarar_governance.topic_type_authoring_profiles_v2.discussion_instructions end;
 delete from qarar_governance.topic_type_origin_scopes_v2 where topic_type_version_id=vid and organization_id=o;
 for target in select value::uuid from jsonb_array_elements_text(settings->'scope_ids') loop
  if scope='councils' and not exists(select 1 from qarar_core.governance_units u join qarar_core.governance_unit_types t on t.id=u.unit_type_id and t.organization_id=u.organization_id where u.id=target and u.organization_id=o and u.status in ('active','inactive') and t.is_council_type) then raise exception using errcode='22023',message='المجلس المحدد غير متاح في مؤسستك'; end if;
  if scope='classes' and not exists(select 1 from qarar_governance.governance_unit_classes c where c.id=target and c.organization_id=o and c.is_active) then raise exception using errcode='22023',message='مستوى المجلس المحدد غير متاح'; end if;
  insert into qarar_governance.topic_type_origin_scopes_v2 values(vid,o,case when scope='councils' then target end,case when scope='classes' then target end);
 end loop;
 -- Source snapshots are taken only from published, active regulation items.
 delete from qarar_governance.topic_type_authorities_v2 a using qarar_governance.legal_authorities_v2 l where a.legal_authority_id=l.id and a.organization_id=o and a.topic_type_version_id=vid and l.organization_id=o and l.source_policy_item_id is not null;
 for target in select value::uuid from jsonb_array_elements_text(settings->'source_item_ids') loop
  select i.*,p.name_ar document_name,v.version_no,v.effective_from,v.effective_to into item from qarar_governance.policy_items i join qarar_governance.policy_versions v on v.id=i.policy_version_id and v.organization_id=i.organization_id join qarar_governance.policies p on p.id=v.policy_id and p.organization_id=v.organization_id
  where i.id=qarar_governance.current_policy_item_v2(target,o) and i.organization_id=o and i.is_active and i.item_type not in ('chapter','section') and p.status='active' and v.legal_status='effective' and v.effective_from<=current_date and (v.effective_to is null or v.effective_to>=current_date) and nullif(btrim(coalesce(i.official_text,i.body_text)),'') is not null;
  if not found then raise exception using errcode='22023',message='اختر بندًا نشطًا من نص لائحة نافذ؛ حدّث الخيارات إذا تغير البند'; end if;
  insert into qarar_governance.legal_authorities_v2(organization_id,source_document_name,source_document_version,article_number,authority_text,authority_kind,source_fingerprint,review_status,activation_allowed,effective_from,effective_to,reviewed_by_user_id,reviewed_at,created_by_user_id,source_policy_item_id)
  values(o,item.document_name,item.version_no::text,item.item_code,coalesce(item.official_text,item.body_text),'jurisdiction',encode(sha256(convert_to('policy-item:'||target::text||':'||coalesce(item.official_text,item.body_text),'UTF8')),'hex'),'approved',true,item.effective_from,item.effective_to,actor,now(),actor,target)
  on conflict(organization_id,source_fingerprint) do nothing returning id into authority;
  if authority is null then select id into authority from qarar_governance.legal_authorities_v2 where organization_id=o and source_fingerprint=encode(sha256(convert_to('policy-item:'||target::text||':'||coalesce(item.official_text,item.body_text),'UTF8')),'hex'); end if;
  insert into qarar_governance.topic_type_authorities_v2(organization_id,topic_type_version_id,legal_authority_id,authority_role,created_by_user_id) values(o,vid,authority,'jurisdiction',actor);
  authority:=null;
 end loop;
 result:=result||jsonb_build_object('authoring',qarar_governance.topic_type_authoring_settings_v2(vid),'validation_summary',qarar_governance.validate_governance_bundle_v2_core((result->>'bundle_id')::uuid));
 update qarar_governance.governance_bundle_command_receipts_v2 set request_fingerprint=fp,response_payload=result where organization_id=o and actor_user_id=actor and command_name='save_governance_bundle_draft_v2' and client_request_id=p_client_request_id;
 return result;
end $function$;

CREATE OR REPLACE FUNCTION qarar_governance.topic_type_authoring_settings_v2(p_version uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 select to_jsonb(p)||jsonb_build_object('scope_ids',coalesce((select jsonb_agg(coalesce(s.council_id,s.governance_class_id)) from qarar_governance.topic_type_origin_scopes_v2 s where s.topic_type_version_id=p_version and s.organization_id=p.organization_id),'[]'::jsonb),
 'source_items',coalesce((select jsonb_agg(jsonb_build_object('id',coalesce(qarar_governance.current_policy_item_v2(l.source_policy_item_id,l.organization_id),l.source_policy_item_id),'reference_number',l.reference_number,'source_document_name',l.source_document_name,'text',l.authority_text)) from qarar_governance.topic_type_authorities_v2 a join qarar_governance.legal_authorities_v2 l on l.id=a.legal_authority_id and l.organization_id=a.organization_id where a.topic_type_version_id=p_version and a.organization_id=p.organization_id and l.source_policy_item_id is not null),'[]'::jsonb))
 from qarar_governance.topic_type_authoring_profiles_v2 p where p.topic_type_version_id=p_version and p.organization_id=qarar_iam.current_organization_id()
$function$;

insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'governance', 'qarar_governance', false
from pg_proc p where p.pronamespace = 'qarar_governance'::regnamespace and p.proname = 'current_policy_item_v2'
on conflict (function_name, identity_arguments) do update set function_oid = excluded.function_oid;

notify pgrst, 'reload schema';
commit;
