-- A user's saved drawn signature, reused by one click when signing minutes.
-- Owner decision: 9 December 2026. Impact map: docs/engineering/impact/SAVED_SIGNATURE_20261209_AR.md
-- The signing contracts are unchanged: the dashboard copies the saved drawing into the signing pad and
-- sends it as any other signature, so each signed minute keeps its own copy.
begin;
create table qarar_iam.user_signatures_v2 (
 user_id uuid primary key, organization_id uuid not null,
 strokes jsonb, revision integer not null default 0 check(revision>=0),
 last_request_id uuid, updated_at timestamptz not null default now(),
 foreign key(user_id,organization_id) references qarar_iam.users(id,organization_id) on delete restrict,
 check(strokes is null or (jsonb_typeof(strokes)='array' and length(strokes::text)<=150000))
);
alter table qarar_iam.user_signatures_v2 enable row level security;
alter table qarar_iam.user_signatures_v2 force row level security;
revoke all on qarar_iam.user_signatures_v2 from public,anon,authenticated,service_role;
grant select,insert,update on qarar_iam.user_signatures_v2 to qarar_iam_executor;
insert into qarar_architecture.entity_registry(entity_name,module_code,legacy_public_view) values('user_signatures_v2','iam',false);

create function qarar_iam.get_my_signature_v2()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare o uuid:=qarar_iam.current_organization_id(); result jsonb;
begin
 if auth.uid() is null or o is null or not exists(select 1 from qarar_iam.users where id=auth.uid() and organization_id=o and status='active' and not must_change_password) then
  raise exception using errcode='42501',message='سجّل الدخول بحساب نشط لعرض توقيعك المحفوظ';
 end if;
 select jsonb_build_object('revision',coalesce(s.revision,0),'has_signature',s.strokes is not null,'strokes',s.strokes)
 into result from (select 1) x left join qarar_iam.user_signatures_v2 s on s.user_id=auth.uid() and s.organization_id=o;
 return result;
end $$;

create function qarar_iam.set_my_signature_v2(p_strokes jsonb,p_expected_revision integer,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare o uuid:=qarar_iam.current_organization_id(); s qarar_iam.user_signatures_v2%rowtype;
begin
 if auth.uid() is null or o is null then raise exception using errcode='42501',message='سجّل الدخول لحفظ توقيعك'; end if;
 perform 1 from qarar_iam.users where id=auth.uid() and organization_id=o and status='active' and not must_change_password for update;
 if not found then raise exception using errcode='42501',message='حفظ التوقيع متاح لحساب نشط فقط'; end if;
 if p_request_id is null or p_expected_revision is null or p_expected_revision<0 then raise exception using errcode='22023',message='طلب حفظ التوقيع غير صالح'; end if;
 if p_strokes is not null then
  if jsonb_typeof(p_strokes)<>'array' or jsonb_array_length(p_strokes)<1 then raise exception using errcode='22023',message='ارسم توقيعك داخل المربع قبل الحفظ.'; end if;
  if length(p_strokes::text)>150000 then raise exception using errcode='22023',message='بيانات التوقيع أكبر من الحد المسموح.'; end if;
  if exists(select 1 from jsonb_array_elements(p_strokes) e where case when jsonb_typeof(e)='array' then jsonb_array_length(e)<2 else true end) then
   raise exception using errcode='22023',message='بيانات التوقيع غير صالحة.';
  end if;
 end if;
 insert into qarar_iam.user_signatures_v2(user_id,organization_id) values(auth.uid(),o) on conflict(user_id) do nothing;
 select * into s from qarar_iam.user_signatures_v2 where user_id=auth.uid() and organization_id=o for update;
 if s.last_request_id=p_request_id then
  if s.strokes is distinct from p_strokes or s.revision<>p_expected_revision+1 then raise exception using errcode='PT409',message='استُخدم الطلب لبيانات مختلفة؛ أعد تحميل توقيعك المحفوظ'; end if;
  return jsonb_build_object('saved',true,'revision',s.revision,'has_signature',s.strokes is not null);
 end if;
 if s.revision<>p_expected_revision then raise exception using errcode='PT409',message='تغيّر توقيعك المحفوظ في صفحة أخرى؛ أعد تحميله قبل التعديل'; end if;
 update qarar_iam.user_signatures_v2 set strokes=p_strokes,revision=revision+1,last_request_id=p_request_id,updated_at=clock_timestamp() where user_id=auth.uid() and organization_id=o returning * into s;
 perform qarar_audit.append_audit_log(o,case when p_strokes is null then 'iam.self.signature_remove' else 'iam.self.signature_update' end,'users',auth.uid(),jsonb_build_object('revision',s.revision,'request_id',p_request_id));
 return jsonb_build_object('saved',true,'revision',s.revision,'has_signature',s.strokes is not null);
end $$;
alter function qarar_iam.get_my_signature_v2() owner to qarar_iam_executor;
alter function qarar_iam.set_my_signature_v2(jsonb,integer,uuid) owner to qarar_iam_executor;
revoke all on function qarar_iam.get_my_signature_v2(),qarar_iam.set_my_signature_v2(jsonb,integer,uuid) from public,anon,authenticated,service_role;
grant execute on function qarar_iam.get_my_signature_v2(),qarar_iam.set_my_signature_v2(jsonb,integer,uuid) to qarar_api_executor;
create function api_v2.get_my_signature_v2() returns jsonb language sql security definer set search_path=pg_catalog as $$select qarar_iam.get_my_signature_v2()$$;
create function api_v2.set_my_signature_v2(p_strokes jsonb,p_expected_revision integer,p_request_id uuid) returns jsonb language sql security definer set search_path=pg_catalog as $$select qarar_iam.set_my_signature_v2($1,$2,$3)$$;
alter function api_v2.get_my_signature_v2() owner to qarar_api_executor;
alter function api_v2.set_my_signature_v2(jsonb,integer,uuid) owner to qarar_api_executor;
revoke all on function api_v2.get_my_signature_v2(),api_v2.set_my_signature_v2(jsonb,integer,uuid) from public,anon,service_role;
grant execute on function api_v2.get_my_signature_v2(),api_v2.set_my_signature_v2(jsonb,integer,uuid) to authenticated;
insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'iam','qarar_iam',false from pg_proc p where p.pronamespace='qarar_iam'::regnamespace and p.proname in ('get_my_signature_v2','set_my_signature_v2');
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
select 'v2',p.proname,'qarar_iam',p.proname,pg_get_function_identity_arguments(p.oid),'iam','authenticated' from pg_proc p where p.pronamespace='api_v2'::regnamespace and p.proname in ('get_my_signature_v2','set_my_signature_v2');
notify pgrst,'reload schema';
commit;
