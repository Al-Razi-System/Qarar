-- Graduate council meeting MTG-2026-000005, 22 December 2026: every «صياغة القرار» failed with
-- duplicate key «decisions_organization_id_decision_no_key», and so would ending the session.
-- Cause: the four functions that create decisions numbered the new one as (count of this year's decisions + 1).
-- Decisions 1 and 2 of 2026 had been removed, so 13 decisions held numbers 3..15 and the next number (14) existed.
-- Fix: the number is the highest existing number of the year + 1, taken under the same per-organisation lock the
-- callers already hold (re-taken here; transaction locks stack), so it never repeats, gaps or not, and several
-- decisions created in one transaction (ending a session) still get consecutive numbers.
begin;

create or replace function qarar_decisions.next_decision_no(p_organization_id uuid)
returns text language plpgsql volatile security definer set search_path = pg_catalog as $$
declare v_year text := to_char(current_date, 'YYYY'); v_next integer;
begin
  if p_organization_id is null then raise exception using errcode = '22023', message = 'المؤسسة مطلوبة لترقيم القرار'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_organization_id::text || ':decision', 0));
  select coalesce(max(substring(d.decision_no from '^DEC-[0-9]{4}-([0-9]+)$')::integer), 0) + 1 into v_next
  from qarar_decisions.decisions d
  where d.organization_id = p_organization_id and d.decision_no like 'DEC-' || v_year || '-%';
  return 'DEC-' || v_year || '-' || lpad(v_next::text, 6, '0');
end $$;

do $$
declare f text; d text; n integer;
begin
  foreach f in array array[
    'qarar_decisions.create_decision_from_voting_round(uuid,text,boolean)',
    'qarar_decisions.record_rejected_vote_resolution_decision(uuid,text,text)',
    'qarar_decisions.record_agenda_item_decision(uuid,text)',
    'qarar_decisions.record_meeting_outcome_decisions(uuid,jsonb)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('next_decision_no' in d) > 0 then continue; end if;
    -- select 'DEC-' || … (count(*) + 1) … into <var> from qarar_decisions.decisions where organization_id = <org> … ;
    n := (select count(*) from regexp_matches(d, 'select\s+''DEC-''\s*\|\|[^;]*?count\(\*\)\s*\+\s*1[^;]*?into\s+\w+\s+from\s+qarar_decisions\.decisions\s+where\s+organization_id\s*=\s*[^\s;]+[^;]*;', 'g'));
    if n <> 1 then raise exception 'decision numbering in % changed (% matches); review this migration', f, n; end if;
    d := regexp_replace(d,
      'select\s+''DEC-''\s*\|\|[^;]*?count\(\*\)\s*\+\s*1[^;]*?into\s+(\w+)\s+from\s+qarar_decisions\.decisions\s+where\s+organization_id\s*=\s*([^\s;]+)[^;]*;',
      '\1 := qarar_decisions.next_decision_no(\2);');
    execute d;
  end loop;
end $$;

alter function qarar_decisions.next_decision_no(uuid) owner to qarar_decisions_executor;
revoke all on function qarar_decisions.next_decision_no(uuid) from public, anon, authenticated, service_role;
insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'decisions', 'qarar_decisions', false
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'qarar_decisions' and p.proname = 'next_decision_no'
on conflict (function_oid) do nothing;

notify pgrst, 'reload schema';
commit;
