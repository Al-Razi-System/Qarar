-- A separately auditable permission and target-scoped contracts let an authorized
-- administrator correct a user's avatar without exposing avatar bytes in user lists.
-- Impact map: docs/engineering/impact/ADMIN_USER_AVATAR_MANAGEMENT_AR.md
begin;

alter function qarar_iam.system_permission_catalog()
  rename to system_permission_catalog_before_admin_avatar;
update qarar_architecture.function_registry
set function_name='system_permission_catalog_before_admin_avatar'
where function_oid='qarar_iam.system_permission_catalog_before_admin_avatar()'::regprocedure;

create function qarar_iam.system_permission_catalog()
returns table(code text,module text,action text,context_scope text,name_ar text,name_en text)
language sql immutable security definer set search_path=pg_catalog as $$
  select * from qarar_iam.system_permission_catalog_before_admin_avatar()
  union all
  select 'iam.users.avatar.manage','iam','users.avatar.manage','organization',
    'إدارة صور المستخدمين','Manage user avatars'
$$;
alter function qarar_iam.system_permission_catalog() owner to qarar_iam_executor;
revoke all on function qarar_iam.system_permission_catalog() from public,anon,authenticated,service_role;

do $$ declare v_org uuid; begin
  for v_org in select id from qarar_core.organizations order by id loop
    perform qarar_iam.sync_system_permission_catalog(v_org);
  end loop;
end $$;

create function qarar_iam.get_managed_user_avatar_v2(
  p_user_id uuid,
  p_include_content boolean default false
) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  o uuid:=qarar_iam.current_organization_id();
  result jsonb;
begin
  perform qarar_iam.assert_permission('iam.users.avatar.manage',null);
  if p_user_id is null or not exists(
    select 1 from qarar_iam.users u where u.id=p_user_id and u.organization_id=o
  ) then
    raise exception using errcode='P0002',message='المستخدم غير موجود في مؤسستك';
  end if;
  select jsonb_build_object(
    'user_id',p_user_id,
    'revision',coalesce(a.revision,0),
    'has_image',a.content is not null,
    'content_base64',case when p_include_content then encode(a.content,'base64') else null end
  ) into result
  from (select 1) x
  left join qarar_iam.user_avatars_v2 a
    on a.user_id=p_user_id and a.organization_id=o;
  return result;
end $$;

create function qarar_iam.set_managed_user_avatar_v2(
  p_user_id uuid,
  p_content_base64 text,
  p_expected_revision integer,
  p_request_id uuid
) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare
  o uuid:=qarar_iam.current_organization_id();
  actor uuid:=auth.uid();
  a qarar_iam.user_avatars_v2%rowtype;
  bytes bytea;
begin
  perform qarar_iam.assert_permission('iam.users.avatar.manage',null);
  if p_user_id is null or actor is null or o is null then
    raise exception using errcode='22023',message='طلب إدارة الصورة غير صالح';
  end if;
  perform 1 from qarar_iam.users u
  where u.id=p_user_id and u.organization_id=o for update;
  if not found then
    raise exception using errcode='P0002',message='المستخدم غير موجود في مؤسستك';
  end if;
  if p_request_id is null or p_expected_revision is null or p_expected_revision<0 then
    raise exception using errcode='22023',message='أعد تحميل صورة المستخدم قبل تعديلها';
  end if;
  if p_content_base64 is not null then
    if length(p_content_base64)>720000 then
      raise exception using errcode='22023',message='الصورة أكبر من الحد المسموح';
    end if;
    begin
      bytes:=decode(p_content_base64,'base64');
    exception when others then
      raise exception using errcode='22023',message='بيانات الصورة غير صالحة';
    end;
    if octet_length(bytes) not between 4 and 524288
      or substring(bytes from 1 for 3)<>decode('ffd8ff','hex') then
      raise exception using errcode='22023',message='بيانات الصورة غير صالحة';
    end if;
  end if;
  insert into qarar_iam.user_avatars_v2(user_id,organization_id)
  values(p_user_id,o) on conflict(user_id) do nothing;
  select * into a from qarar_iam.user_avatars_v2
  where user_id=p_user_id and organization_id=o for update;
  if a.last_request_id=p_request_id then
    if a.content is distinct from bytes or a.revision<>p_expected_revision+1 then
      raise exception using errcode='PT409',message='استُخدم الطلب لبيانات مختلفة؛ أعد تحميل صورة المستخدم';
    end if;
    return jsonb_build_object('saved',true,'user_id',p_user_id,
      'revision',a.revision,'has_image',a.content is not null,'idempotent_replay',true);
  end if;
  if a.revision<>p_expected_revision then
    raise exception using errcode='PT409',message='تغيرت صورة المستخدم في صفحة أخرى؛ أعد تحميلها قبل التعديل';
  end if;
  update qarar_iam.user_avatars_v2
  set content=bytes,revision=revision+1,last_request_id=p_request_id,updated_at=clock_timestamp()
  where user_id=p_user_id and organization_id=o returning * into a;
  perform qarar_audit.append_audit_log(
    o,
    case when bytes is null then 'iam.admin.avatar_remove' else 'iam.admin.avatar_update' end,
    'users',p_user_id,
    jsonb_build_object('revision',a.revision,'request_id',p_request_id,'managed_by_user_id',actor)
  );
  return jsonb_build_object('saved',true,'user_id',p_user_id,
    'revision',a.revision,'has_image',a.content is not null,'idempotent_replay',false);
end $$;

alter function qarar_iam.get_managed_user_avatar_v2(uuid,boolean) owner to qarar_iam_executor;
alter function qarar_iam.set_managed_user_avatar_v2(uuid,text,integer,uuid) owner to qarar_iam_executor;
revoke all on function qarar_iam.get_managed_user_avatar_v2(uuid,boolean),
  qarar_iam.set_managed_user_avatar_v2(uuid,text,integer,uuid)
from public,anon,authenticated,service_role;
grant execute on function qarar_iam.get_managed_user_avatar_v2(uuid,boolean),
  qarar_iam.set_managed_user_avatar_v2(uuid,text,integer,uuid)
to qarar_api_executor;

create function api_v2.get_managed_user_avatar_v2(
  p_user_id uuid,p_include_content boolean default false
) returns jsonb language sql security definer set search_path=pg_catalog as $$
  select qarar_iam.get_managed_user_avatar_v2($1,$2)
$$;
create function api_v2.set_managed_user_avatar_v2(
  p_user_id uuid,p_content_base64 text,p_expected_revision integer,p_request_id uuid
) returns jsonb language sql security definer set search_path=pg_catalog as $$
  select qarar_iam.set_managed_user_avatar_v2($1,$2,$3,$4)
$$;
alter function api_v2.get_managed_user_avatar_v2(uuid,boolean) owner to qarar_api_executor;
alter function api_v2.set_managed_user_avatar_v2(uuid,text,integer,uuid) owner to qarar_api_executor;
revoke all on function api_v2.get_managed_user_avatar_v2(uuid,boolean),
  api_v2.set_managed_user_avatar_v2(uuid,text,integer,uuid)
from public,anon,service_role;
grant execute on function api_v2.get_managed_user_avatar_v2(uuid,boolean),
  api_v2.set_managed_user_avatar_v2(uuid,text,integer,uuid)
to authenticated;

insert into qarar_architecture.function_registry
  (function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'iam','qarar_iam',false
from pg_proc p where p.pronamespace='qarar_iam'::regnamespace
  and p.proname in ('system_permission_catalog','get_managed_user_avatar_v2','set_managed_user_avatar_v2')
on conflict(function_oid) do nothing;
insert into qarar_architecture.api_contract_registry
  (api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
select 'v2',p.proname,'qarar_iam',p.proname,pg_get_function_identity_arguments(p.oid),'iam','authenticated'
from pg_proc p where p.pronamespace='api_v2'::regnamespace
  and p.proname in ('get_managed_user_avatar_v2','set_managed_user_avatar_v2');

notify pgrst,'reload schema';
commit;
