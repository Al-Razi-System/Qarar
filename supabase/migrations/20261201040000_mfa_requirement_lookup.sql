-- Every dashboard request asked the database for the caller's full access context (roles, permissions
-- and a scan of every governance unit through actor_can_submit_scoped_v2) only to learn whether the
-- caller must hold an AAL2 session. Since 28 November 2026 it ran 11,553 times at 362 ms on average
-- and doubled the round trips of every live-meeting action. This contract answers only that question,
-- with the same rule the server applied to the full context: a system administrator, an iam.*
-- permission, or a break-glass role requires MFA.
-- Impact map: docs/engineering/impact/MEETING_ROOM_REQUEST_LOAD_AR.md
begin;

create function qarar_iam.current_user_requires_mfa_v2()
returns jsonb language sql stable security definer set search_path=pg_catalog
as $$
  select jsonb_build_object('requires_mfa', coalesce((
    select u.is_system_admin
      or exists (
        select 1
        from qarar_iam.memberships m
        join qarar_iam.roles r on r.id=m.role_id and r.organization_id=m.organization_id
        where m.user_id=u.id and m.organization_id=u.organization_id and m.membership_status='active'
          and r.is_active and (m.end_date is null or m.end_date>=current_date)
          and (r.code ~* 'break[-_]?glass'
            or exists (
              select 1 from qarar_iam.role_permissions rp
              join qarar_iam.permissions p on p.id=rp.permission_id and p.organization_id=rp.organization_id
              where rp.role_id=r.id and rp.organization_id=m.organization_id and rp.is_active and p.is_active
                and p.code like 'iam.%')))
    from qarar_iam.users u
    where u.id=auth.uid() and u.status='active' and u.organization_id=qarar_iam.current_organization_id()
  ), false));
$$;
create function api_v2.get_my_mfa_requirement_v2()
returns jsonb language sql stable security definer set search_path=pg_catalog
as $$select qarar_iam.current_user_requires_mfa_v2()$$;

alter function qarar_iam.current_user_requires_mfa_v2() owner to qarar_iam_executor;
alter function api_v2.get_my_mfa_requirement_v2() owner to qarar_api_executor;
revoke all on function qarar_iam.current_user_requires_mfa_v2() from public,anon,authenticated,service_role;
grant execute on function qarar_iam.current_user_requires_mfa_v2() to qarar_api_executor;
revoke all on function api_v2.get_my_mfa_requirement_v2() from public,anon,service_role;
grant execute on function api_v2.get_my_mfa_requirement_v2() to authenticated;
insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'iam','qarar_iam',false
from pg_proc p where p.oid='qarar_iam.current_user_requires_mfa_v2()'::regprocedure
on conflict(function_oid) do nothing;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values('v2','get_my_mfa_requirement_v2','qarar_iam','current_user_requires_mfa_v2','','iam','authenticated')
on conflict(api_version,contract_name,identity_arguments) do nothing;

notify pgrst,'reload schema';
commit;
