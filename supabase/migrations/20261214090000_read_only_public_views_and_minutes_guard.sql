-- 1. Public compatibility views are read-only surfaces (compatibility_surface_registry.client_read_only). Supabase's default
--    privileges handed anon and authenticated INSERT/UPDATE/DELETE on every view recreated in public. The views are
--    security_invoker, so the module tables still refused the writes, but the grants removed a layer of defence and broke the
--    runtime security contract (test 14). The writes are revoked, and the default privileges no longer grant them to new objects.
-- 2. The old minutes approval contract delegates its guard to request_minutes_return; it now checks the actor itself first.
-- Forward-only. No behaviour visible to users changes: reads stay granted and no client writes through these views.
begin;

do $$
declare v record;
begin
  for v in select c.oid::regclass as rel from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'v'
      and not exists (select 1 from pg_depend d where d.classid = 'pg_class'::regclass and d.objid = c.oid and d.deptype = 'e')
  loop
    execute format('revoke insert, update, delete, truncate, references, trigger on %s from anon, authenticated', v.rel);
  end loop;
end $$;

alter default privileges for role postgres in schema public revoke insert, update, delete, truncate, references, trigger on tables from anon, authenticated;
alter default privileges for role supabase_admin in schema public revoke insert, update, delete, truncate, references, trigger on tables from anon, authenticated;

create or replace function qarar_minutes.respond_meeting_minutes_approval(p_approval_id uuid, p_decision text, p_notes text, p_expected_updated_at timestamp with time zone)
returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
begin
  if auth.uid() is null then raise exception 'يلزم تسجيل الدخول.' using errcode = '42501'; end if;
  if p_decision not in('approve','return') then raise exception 'قرار المصادقة غير صحيح.' using errcode='22023'; end if;
  if p_decision='return' then
    return qarar_minutes.request_minutes_return(p_approval_id,p_notes,p_expected_updated_at)
      || jsonb_build_object('approval_id',p_approval_id,'decision','return');
  end if;
  -- A signature is a drawing bound to the final text; an approval without one is not accepted (closed 10 December 2026).
  raise exception 'المصادقة على المحضر تكون برسم توقيعك في مربع التوقيع.' using errcode='22023', detail='minutes.approval.approve_requires_signature';
end $function$;

commit;
