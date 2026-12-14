-- Reads a council's member order as the minutes use it: leadership first, then the saved order, then the name.
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
begin;
create function qarar_iam.get_member_display_order_v2(p_unit_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare o uuid := qarar_iam.current_organization_id();
begin
  if auth.uid() is null or not (qarar_iam.has_unit_role_code(p_unit_id, array['council_chair', 'council_rapporteur'])
      or qarar_iam.has_permission('governance.memberships.manage', p_unit_id)) then
    raise exception using errcode = '42501', message = 'ترتيب الأعضاء من اختصاص رئيس المجلس ومقرره ومدير المجلس.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'full_name_ar', x.full_name_ar, 'role_name_ar', x.role_name_ar, 'is_leadership', x.rk < 3)
      order by x.rk, x.display_order nulls last, x.full_name_ar)
    from (select ms.user_id, u.full_name_ar, min(case r.code when 'council_chair' then 1 when 'council_rapporteur' then 2 else 3 end) rk,
        min(ms.display_order) display_order, (array_agg(r.name_ar order by case r.code when 'council_chair' then 1 when 'council_rapporteur' then 2 else 3 end))[1] role_name_ar
      from qarar_iam.memberships ms join qarar_iam.roles r on r.id = ms.role_id join qarar_iam.users u on u.id = ms.user_id
      where ms.organization_id = o and ms.governance_unit_id = p_unit_id and ms.membership_status = 'active'
      group by ms.user_id, u.full_name_ar) x), '[]'::jsonb);
end $$;
alter function qarar_iam.get_member_display_order_v2(uuid) owner to qarar_iam_executor;
revoke all on function qarar_iam.get_member_display_order_v2(uuid) from public, anon, authenticated, service_role;
grant execute on function qarar_iam.get_member_display_order_v2(uuid) to qarar_api_executor;
insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'iam', 'qarar_iam', false from pg_proc p
where p.oid = 'qarar_iam.get_member_display_order_v2(uuid)'::regprocedure on conflict (function_oid) do nothing;
create function api_v2.get_member_display_order_v2(p_unit_id uuid) returns jsonb language sql stable security definer set search_path = pg_catalog
as $$ select qarar_iam.get_member_display_order_v2($1) $$;
alter function api_v2.get_member_display_order_v2(uuid) owner to qarar_api_executor;
revoke all on function api_v2.get_member_display_order_v2(uuid) from public, anon, service_role;
grant execute on function api_v2.get_member_display_order_v2(uuid) to authenticated;
insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
values ('v2', 'get_member_display_order_v2', 'qarar_iam', 'get_member_display_order_v2', 'p_unit_id uuid', 'iam', 'authenticated');
notify pgrst, 'reload schema';
commit;
