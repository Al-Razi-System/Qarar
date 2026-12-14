-- The function registry is keyed by OID, and a database restored from a dump gives every function a new OID: the rows stay,
-- but point at nothing, and the security contracts (tests 36, 14) count the live functions as unregistered. This repair binds
-- each stale row to the live function with the same schema, name and identity arguments. Idempotent and scoped: rows already
-- bound are untouched, a stale row whose function is already registered under its live OID is dropped, and rows with no live
-- function are kept for review. A database built from migrations has no stale rows, so this is a no-op there.
begin;

create temporary table rebind on commit drop as
select r.function_oid as old_oid, p.oid as new_oid
from qarar_architecture.function_registry r
join pg_proc p on p.pronamespace = r.owning_schema::regnamespace and p.proname = r.function_name
  and pg_get_function_identity_arguments(p.oid) = r.identity_arguments
where not exists (select 1 from pg_proc live where live.oid = r.function_oid);

delete from qarar_architecture.function_registry r using rebind b
where r.function_oid = b.old_oid
  and exists (select 1 from qarar_architecture.function_registry k where k.function_oid = b.new_oid);

update qarar_architecture.function_registry r set function_oid = b.new_oid
from rebind b where r.function_oid = b.old_oid;

-- Once the registry sees the live functions, one reviewed dependency surfaces: approving minutes before every signature
-- (20261209020000) releases the approved agenda topics through the meetings module. The grant exists; it is registered here.
insert into qarar_architecture.module_function_execute_allowlist(source_module, target_schema, function_name, identity_arguments, rationale)
values ('minutes', 'qarar_meetings', 'release_approved_agenda_topics_after_minutes', 'p_meeting_id uuid, p_actor_user_id uuid',
  'Release the approved agenda topics when the minutes are approved')
on conflict do nothing;

do $$
declare v_left integer;
begin
  select count(*) into v_left from qarar_architecture.function_registry r where not exists (select 1 from pg_proc p where p.oid = r.function_oid);
  raise notice 'function registry: % rows still without a live function', v_left;
end $$;

commit;
