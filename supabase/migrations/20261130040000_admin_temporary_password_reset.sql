-- A system administrator can give an existing user a temporary password that only lets them choose a
-- new one. Two service steps surround the Auth password change made by the iam-admin Edge function:
-- begin locks the account into the replacement path (and revokes its sessions) before the password
-- changes, confirm records the new baseline after it. If anything fails in between, the account stays
-- in the replacement path, so a password the administrator knows never works as a normal login.
-- The 7-day replacement window now runs from when the temporary password was issued, not from account
-- creation; accounts already waiting keep their window through coalesce(issued_at, created_at).
-- Impact map: docs/engineering/impact/ADMIN_TEMPORARY_PASSWORD_RESET_AR.md
begin;

alter table qarar_iam.users add column temporary_password_issued_at timestamptz;

create or replace function qarar_iam.service_get_temporary_password_state(p_user_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
 if auth.role()<>'service_role' then raise exception using errcode='42501',message='service role required'; end if;
 select jsonb_build_object('user_id',id,'must_change_password',must_change_password,
  'expires_at',coalesce(temporary_password_issued_at,created_at)+interval '7 days') into result
 from qarar_iam.users where id=p_user_id and status='active';
 if result is null then raise exception using errcode='42501',message='الحساب غير متاح'; end if;
 return result;
end $$;

create or replace function qarar_iam.service_claim_temporary_password(p_user_id uuid,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare u qarar_iam.users%rowtype;
begin
 if auth.role()<>'service_role' then raise exception using errcode='42501',message='service role required'; end if;
 if p_request_id is null then raise exception using errcode='22023',message='معرف المحاولة مطلوب'; end if;
 select * into u from qarar_iam.users where id=p_user_id for update;
 if not found or u.status<>'active' or not u.must_change_password
  or coalesce(u.temporary_password_issued_at,u.created_at)+interval '7 days'<clock_timestamp() then
  raise exception using errcode='42501',message='جلسة الاستبدال غير صالحة أو انتهت صلاحيتها'; end if;
 if u.password_change_claim is not null and u.password_change_claim_until>clock_timestamp() then
  raise exception using errcode='40001',message='توجد محاولة استبدال جارية؛ انتظر قبل المحاولة'; end if;
 update qarar_iam.users set password_change_claim=p_request_id,password_change_claim_until=clock_timestamp()+interval '5 minutes' where id=p_user_id;
 return jsonb_build_object('claimed',true);
end $$;

create or replace function qarar_iam.service_finish_temporary_password(p_user_id uuid,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare u qarar_iam.users%rowtype; baseline text;
begin
 if auth.role()<>'service_role' then raise exception using errcode='42501',message='service role required'; end if;
 select * into u from qarar_iam.users where id=p_user_id for update;
 if not found or u.status<>'active' then raise exception using errcode='42501',message='الحساب غير متاح'; end if;
 if u.password_change_receipt=p_request_id and not u.must_change_password then return jsonb_build_object('completed',true,'replay',true); end if;
 if not u.must_change_password or u.password_change_claim is distinct from p_request_id or u.password_change_claim_until<clock_timestamp() then
  raise exception using errcode='40001',message='محاولة الاستبدال غير متاحة'; end if;
 select encrypted_password into baseline from auth.users where id=p_user_id;
 if baseline is null or baseline=u.temporary_password_hash then raise exception using errcode='22023',message='اختر كلمة مرور مختلفة عن المؤقتة'; end if;
 perform qarar_iam.service_revoke_auth_sessions(p_user_id,p_user_id,null,'temporary password replaced');
 update qarar_iam.users set must_change_password=false,require_live_auth_session=true,temporary_password_hash=null,
 temporary_password_issued_at=null,password_change_claim=null,password_change_claim_until=null,password_change_receipt=p_request_id where id=p_user_id;
 insert into qarar_audit.audit_logs(organization_id,actor_user_id,action,entity_type,entity_id,metadata)
 values(u.organization_id,p_user_id,'iam.temporary_password.complete','users',p_user_id,jsonb_build_object('request_id',p_request_id));
 return jsonb_build_object('completed',true,'replay',false);
end $$;

-- Who may reset whom: an active system administrator who is not themself waiting to replace a password,
-- for another active user of the same organization. Returns the organization.
create function qarar_iam.temporary_password_reset_scope(p_actor_user_id uuid,p_user_id uuid)
returns uuid language plpgsql stable security definer set search_path=pg_catalog as $$
declare o uuid; target qarar_iam.users%rowtype;
begin
 select organization_id into o from qarar_iam.users
 where id=p_actor_user_id and status='active' and is_system_admin and not must_change_password;
 if o is null or not qarar_iam.actor_has_permission(p_actor_user_id,'iam.users.manage',null) then
  raise exception using errcode='42501',message='تعيين كلمة مرور مؤقتة متاح لمدير النظام فقط'; end if;
 if p_user_id=p_actor_user_id then
  raise exception using errcode='22023',message='لا تعيّن كلمة مؤقتة لحسابك؛ استخدم «تغيير كلمة المرور» في حسابك'; end if;
 select * into target from qarar_iam.users where id=p_user_id and organization_id=o;
 if not found then raise exception using errcode='42501',message='المستخدم خارج مؤسستك'; end if;
 if target.status<>'active' then
  raise exception using errcode='55000',message='الحساب غير نشط؛ فعّله أو فك قفله أولاً ثم عيّن كلمة المرور'; end if;
 return o;
end $$;

create function qarar_iam.service_begin_temporary_password_reset(p_actor_user_id uuid,p_user_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare o uuid; current_hash text; revoked integer;
begin
 if auth.role()<>'service_role' then raise exception using errcode='42501',message='service role required'; end if;
 o:=qarar_iam.temporary_password_reset_scope(p_actor_user_id,p_user_id);
 perform 1 from qarar_iam.users where id=p_user_id for update;
 select coalesce(nullif(encrypted_password,''),'none') into current_hash from auth.users where id=p_user_id;
 if current_hash is null then raise exception using errcode='22023',message='هوية الدخول للمستخدم غير موجودة'; end if;
 -- From here the account has no tenant context except the replacement path.
 update qarar_iam.users set must_change_password=true,temporary_password_hash=current_hash,
  temporary_password_issued_at=clock_timestamp(),password_change_claim=null,password_change_claim_until=null
 where id=p_user_id;
 revoked:=qarar_iam.service_revoke_auth_sessions(p_actor_user_id,p_user_id,null,'temporary password issued by system administrator');
 return jsonb_build_object('user_id',p_user_id,'must_change_password',true,'auth_sessions_revoked',revoked);
end $$;

create function qarar_iam.service_confirm_temporary_password_reset(p_actor_user_id uuid,p_user_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare o uuid; u qarar_iam.users%rowtype; new_hash text;
begin
 if auth.role()<>'service_role' then raise exception using errcode='42501',message='service role required'; end if;
 o:=qarar_iam.temporary_password_reset_scope(p_actor_user_id,p_user_id);
 select * into u from qarar_iam.users where id=p_user_id for update;
 if not u.must_change_password then
  raise exception using errcode='55000',message='لم تبدأ عملية تعيين كلمة المرور المؤقتة لهذا الحساب'; end if;
 select encrypted_password into new_hash from auth.users where id=p_user_id;
 if nullif(new_hash,'') is null or new_hash=u.temporary_password_hash then
  raise exception using errcode='22023',message='لم تتغير كلمة المرور بعد؛ أعد المحاولة'; end if;
 update qarar_iam.users set temporary_password_hash=new_hash,temporary_password_issued_at=clock_timestamp() where id=p_user_id;
 insert into qarar_audit.audit_logs(organization_id,actor_user_id,action,entity_type,entity_id,metadata)
 values(o,p_actor_user_id,'iam.temporary_password.reset','users',p_user_id,'{"must_change_password":true}'::jsonb);
 return jsonb_build_object('user_id',p_user_id,'must_change_password',true,
  'expires_at',clock_timestamp()+interval '7 days');
end $$;

create function api_v2.service_begin_temporary_password_reset_v2(p_actor_user_id uuid,p_user_id uuid)
returns jsonb language sql security definer set search_path=pg_catalog as $$select qarar_iam.service_begin_temporary_password_reset($1,$2)$$;
create function api_v2.service_confirm_temporary_password_reset_v2(p_actor_user_id uuid,p_user_id uuid)
returns jsonb language sql security definer set search_path=pg_catalog as $$select qarar_iam.service_confirm_temporary_password_reset($1,$2)$$;

alter function qarar_iam.temporary_password_reset_scope(uuid,uuid) owner to qarar_iam_executor;
alter function qarar_iam.service_begin_temporary_password_reset(uuid,uuid) owner to qarar_iam_executor;
alter function qarar_iam.service_confirm_temporary_password_reset(uuid,uuid) owner to qarar_iam_executor;
alter function api_v2.service_begin_temporary_password_reset_v2(uuid,uuid) owner to qarar_api_executor;
alter function api_v2.service_confirm_temporary_password_reset_v2(uuid,uuid) owner to qarar_api_executor;
revoke all on function qarar_iam.temporary_password_reset_scope(uuid,uuid),
 qarar_iam.service_begin_temporary_password_reset(uuid,uuid),qarar_iam.service_confirm_temporary_password_reset(uuid,uuid)
 from public,anon,authenticated,service_role;
grant execute on function qarar_iam.service_begin_temporary_password_reset(uuid,uuid),
 qarar_iam.service_confirm_temporary_password_reset(uuid,uuid) to qarar_api_executor;
revoke all on function api_v2.service_begin_temporary_password_reset_v2(uuid,uuid),
 api_v2.service_confirm_temporary_password_reset_v2(uuid,uuid) from public,anon,authenticated;
grant execute on function api_v2.service_begin_temporary_password_reset_v2(uuid,uuid),
 api_v2.service_confirm_temporary_password_reset_v2(uuid,uuid) to service_role;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'iam','qarar_iam',false from pg_proc p
where p.pronamespace='qarar_iam'::regnamespace and p.proname in ('temporary_password_reset_scope','service_begin_temporary_password_reset','service_confirm_temporary_password_reset')
on conflict(function_oid) do update set function_name=excluded.function_name,identity_arguments=excluded.identity_arguments,
 module_code=excluded.module_code,owning_schema=excluded.owning_schema,is_rls_predicate=false;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience) values
('v2','service_begin_temporary_password_reset_v2','qarar_iam','service_begin_temporary_password_reset','p_actor_user_id uuid, p_user_id uuid','iam','service_role'),
('v2','service_confirm_temporary_password_reset_v2','qarar_iam','service_confirm_temporary_password_reset','p_actor_user_id uuid, p_user_id uuid','iam','service_role')
on conflict(api_version,contract_name,identity_arguments) do update set implementation_schema=excluded.implementation_schema,
 implementation_name=excluded.implementation_name,module_code=excluded.module_code,audience=excluded.audience;

notify pgrst,'reload schema';
commit;
