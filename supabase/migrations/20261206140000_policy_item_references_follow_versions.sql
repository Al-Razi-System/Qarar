-- Classification references to regulation items now follow the regulation through its versions.
-- Each regulation version holds its own copy of every item (new ids, `supersedes_item_id` linking each to its
-- predecessor) so history stays exact, but a classification's legal basis is the *article*, not one frozen copy.
-- When a version becomes effective, every reference to an item it supersedes (directly or through earlier
-- versions) is moved to the new item. The approved text snapshot on the authority is never rewritten; whether
-- the regulation text has since changed is reported (`source_changed`) and refreshed when the classification is saved.
begin;

create function qarar_governance.carry_policy_item_references_v2(p_version_id uuid)
returns integer language plpgsql security definer set search_path = pg_catalog as $$
declare v_org uuid; v_count integer;
begin
  select organization_id into v_org from qarar_governance.policy_versions where id = p_version_id and legal_status = 'effective';
  if v_org is null then return 0; end if;
  with recursive chain(item_id, ancestor_id, depth) as (
    select i.id, i.supersedes_item_id, 1 from qarar_governance.policy_items i
    where i.policy_version_id = p_version_id and i.organization_id = v_org and i.supersedes_item_id is not null
    union all
    select c.item_id, p.supersedes_item_id, c.depth + 1 from chain c
    join qarar_governance.policy_items p on p.id = c.ancestor_id and p.organization_id = v_org
    where p.supersedes_item_id is not null and c.depth < 100
  )
  update qarar_governance.legal_authorities_v2 l
  set source_policy_item_id = chain.item_id, updated_at = clock_timestamp()
  from chain
  where l.organization_id = v_org and l.source_policy_item_id = chain.ancestor_id;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

create function qarar_governance.policy_item_is_current_v2(p_item_id uuid, p_organization_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog as $$
  select exists(
    select 1 from qarar_governance.policy_items i
    join qarar_governance.policy_versions v on v.id = i.policy_version_id and v.organization_id = i.organization_id
    where i.id = p_item_id and i.organization_id = p_organization_id and i.is_active
      and v.legal_status = 'effective' and v.effective_from <= current_date and (v.effective_to is null or v.effective_to >= current_date))
$$;

create function qarar_governance.policy_item_source_changed_v2(p_authority_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog as $$
  select coalesce((
    select btrim(l.authority_text) is distinct from btrim(coalesce(i.official_text, i.body_text))
    from qarar_governance.legal_authorities_v2 l
    join qarar_governance.policy_items i on i.id = l.source_policy_item_id and i.organization_id = l.organization_id
    where l.id = p_authority_id), false)
$$;

create function qarar_governance.carry_policy_item_references_trg()
returns trigger language plpgsql security definer set search_path = pg_catalog as $$
begin
  perform qarar_governance.carry_policy_item_references_v2(new.id);
  return null;
end $$;

create trigger carry_policy_item_references
  after update of legal_status on qarar_governance.policy_versions
  for each row when (new.legal_status = 'effective' and old.legal_status is distinct from 'effective')
  execute function qarar_governance.carry_policy_item_references_trg();

do $$
declare f text;
begin
  foreach f in array array['carry_policy_item_references_v2(uuid)','policy_item_is_current_v2(uuid,uuid)','policy_item_source_changed_v2(uuid)','carry_policy_item_references_trg()'] loop
    execute format('alter function qarar_governance.%s owner to qarar_governance_executor', f);
    execute format('revoke all on function qarar_governance.%s from public, anon, authenticated, service_role', f);
  end loop;
end $$;

-- Existing references that already lag behind the regulation catch up once (idempotent).
select qarar_governance.carry_policy_item_references_v2(v.id)
from qarar_governance.policy_versions v where v.legal_status = 'effective';

CREATE OR REPLACE FUNCTION qarar_governance.topic_type_authoring_settings_v2(p_version uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 select to_jsonb(p)||jsonb_build_object('scope_ids',coalesce((select jsonb_agg(coalesce(s.council_id,s.governance_class_id)) from qarar_governance.topic_type_origin_scopes_v2 s where s.topic_type_version_id=p_version and s.organization_id=p.organization_id),'[]'::jsonb),
 'source_items',coalesce((select jsonb_agg(jsonb_build_object('id',coalesce(qarar_governance.current_policy_item_v2(l.source_policy_item_id,l.organization_id),l.source_policy_item_id),'reference_number',l.reference_number,'source_document_name',l.source_document_name,'text',l.authority_text,'is_current',qarar_governance.policy_item_is_current_v2(l.source_policy_item_id,l.organization_id),'source_changed',qarar_governance.policy_item_source_changed_v2(l.id))) from qarar_governance.topic_type_authorities_v2 a join qarar_governance.legal_authorities_v2 l on l.id=a.legal_authority_id and l.organization_id=a.organization_id where a.topic_type_version_id=p_version and a.organization_id=p.organization_id and l.source_policy_item_id is not null),'[]'::jsonb))
 from qarar_governance.topic_type_authoring_profiles_v2 p where p.topic_type_version_id=p_version and p.organization_id=qarar_iam.current_organization_id()
$function$;

insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'governance', 'qarar_governance', false
from pg_proc p where p.pronamespace = 'qarar_governance'::regnamespace
  and p.proname in ('carry_policy_item_references_v2','policy_item_is_current_v2','policy_item_source_changed_v2','carry_policy_item_references_trg')
on conflict (function_name, identity_arguments) do update set function_oid = excluded.function_oid;

notify pgrst, 'reload schema';
commit;
