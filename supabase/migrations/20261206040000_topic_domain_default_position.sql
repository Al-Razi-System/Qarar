-- A domain created without a position (the governance bundle save creates a classification by code,
-- and older fixtures insert them directly) lands just before «ما يستجد من أعمال» instead of failing
-- the not-null rule added with the managed domains.
begin;

alter table qarar_governance.topic_classifications_v2 alter column sort_order drop not null;

create function qarar_governance.place_new_topic_domain()
returns trigger language plpgsql security definer set search_path = pg_catalog as $$
declare v_emerging integer;
begin
  if new.sort_order is not null then return new; end if;
  select sort_order into v_emerging from qarar_governance.topic_classifications_v2
   where organization_id = new.organization_id and system_key = 'emerging';
  if v_emerging is null then
    select coalesce(max(sort_order), 0) + 1 into new.sort_order from qarar_governance.topic_classifications_v2 where organization_id = new.organization_id;
  else
    update qarar_governance.topic_classifications_v2 set sort_order = sort_order + 1
     where organization_id = new.organization_id and sort_order >= v_emerging;
    new.sort_order := v_emerging;
  end if;
  return new;
end $$;
alter function qarar_governance.place_new_topic_domain() owner to qarar_governance_executor;
revoke all on function qarar_governance.place_new_topic_domain() from public, anon, authenticated, service_role;

create trigger topic_classifications_place_domain before insert on qarar_governance.topic_classifications_v2
for each row execute function qarar_governance.place_new_topic_domain();

insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'governance', 'qarar_governance', false
from pg_proc p where p.pronamespace = 'qarar_governance'::regnamespace and p.proname = 'place_new_topic_domain'
on conflict (function_name, identity_arguments) do update set function_oid = excluded.function_oid;

commit;
