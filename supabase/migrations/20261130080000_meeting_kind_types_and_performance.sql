-- Follow-up of 20261130070000. The meeting-types screen shows and sets a type's kind, and the follow-up
-- centre counts an extraordinary meeting apart from the plan cycle: it is not on time, late or missed
-- against the plan, so it is left out of the rhythm, the on-time ratio and the two-missed rule, while
-- its attendance and minutes still count. Owner decision: 30 November 2026.
-- Impact map: docs/engineering/impact/MEETING_KIND_REGULAR_EXTRAORDINARY_AR.md
begin;

-- 1. The list carries each type's kind.
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('qarar_meetings.admin_list_meeting_types(text,boolean)'::regprocedure);
  if position('select t.id,t.code,t.name_ar,t.name_en,t.description,t.is_active,t.created_at,t.updated_at,' in v_def) = 0 then
    raise exception 'admin_list_meeting_types changed shape; review this migration';
  end if;
  execute replace(v_def, 'select t.id,t.code,t.name_ar,t.name_en,t.description,t.is_active,t.created_at,t.updated_at,',
    'select t.id,t.code,t.name_ar,t.name_en,t.description,t.is_active,t.kind,t.created_at,t.updated_at,');
end
$$;

-- 2. A new type is created with its kind; the kind does not change afterwards, so meetings keep their meaning.
create function qarar_meetings.admin_create_meeting_type_v2(p_name_ar text, p_description text default null, p_kind text default 'regular')
returns jsonb language plpgsql security definer set search_path to 'pg_catalog'
as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_kind text := coalesce(nullif(p_kind,''),'regular');
  v_id uuid;
  v_code text := 'meeting-type-' || substr(replace(gen_random_uuid()::text,'-',''),1,12);
  v_updated_at timestamptz;
begin
  if not (qarar_iam.is_system_admin() or qarar_iam.has_role_code(array['governance_admin'])) then
    raise exception using errcode='42501', message='ليس لديك صلاحية إدارة أنواع الاجتماعات';
  end if;
  if char_length(btrim(coalesce(p_name_ar,'')))<3 then
    raise exception using errcode='22023', message='اسم نوع الاجتماع يجب أن يحتوي على 3 أحرف على الأقل';
  end if;
  if v_kind not in ('regular','extraordinary') then
    raise exception using errcode='22023', message='صنف نوع الاجتماع يجب أن يكون محوكمًا أو استثنائيًا';
  end if;
  insert into qarar_meetings.meeting_types(organization_id,code,name_ar,description,is_active,kind)
  values(v_org,v_code,btrim(p_name_ar),nullif(btrim(coalesce(p_description,'')),''),true,v_kind)
  returning id,updated_at into v_id,v_updated_at;
  perform qarar_audit.append_audit_log(v_org,'meeting_type.created','meeting_type',v_id,
    jsonb_build_object('code',v_code,'name_ar',btrim(p_name_ar),'kind',v_kind));
  return jsonb_build_object('id',v_id,'code',v_code,'kind',v_kind,'is_active',true,'updated_at',v_updated_at);
end;
$$;
create function api_v2.admin_create_meeting_type_v2(p_name_ar text, p_description text default null, p_kind text default 'regular')
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_meetings.admin_create_meeting_type_v2(p_name_ar,p_description,p_kind)$$;
alter function qarar_meetings.admin_create_meeting_type_v2(text,text,text) owner to qarar_meetings_executor;
alter function api_v2.admin_create_meeting_type_v2(text,text,text) owner to qarar_api_executor;
revoke all on function qarar_meetings.admin_create_meeting_type_v2(text,text,text) from public,anon,authenticated,service_role;
grant execute on function qarar_meetings.admin_create_meeting_type_v2(text,text,text) to qarar_api_executor;
revoke all on function api_v2.admin_create_meeting_type_v2(text,text,text) from public,anon,service_role;
grant execute on function api_v2.admin_create_meeting_type_v2(text,text,text) to authenticated;
insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'meetings','qarar_meetings',false
from pg_proc p where p.oid='qarar_meetings.admin_create_meeting_type_v2(text,text,text)'::regprocedure
on conflict(function_oid) do nothing;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values('v2','admin_create_meeting_type_v2','qarar_meetings','admin_create_meeting_type_v2','p_name_ar text, p_description text, p_kind text','meetings','authenticated')
on conflict(api_version,contract_name,identity_arguments) do nothing;

-- 3. The session ledger names an extraordinary meeting as such; it is never on time, late or missed against the plan.
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('qarar_meetings.council_sessions_v2'::regproc);
  if position($q$    case when b.status='not_held' then 'missed'$q$ in v_def) = 0
     or position($q$    from qarar_meetings.meetings m
    where m.organization_id=p_org$q$ in v_def) = 0
     or position($q$select m.id, m.governance_unit_id,$q$ in v_def) = 0 then
    raise exception 'council_sessions_v2 changed shape; review this migration';
  end if;
  v_def := replace(v_def, $q$select m.id, m.governance_unit_id,$q$,
    $q$select coalesce(mt.kind,'regular')='extraordinary' extraordinary, m.id, m.governance_unit_id,$q$);
  v_def := replace(v_def, $q$    from qarar_meetings.meetings m
    where m.organization_id=p_org$q$,
    $q$    from qarar_meetings.meetings m
    left join qarar_meetings.meeting_types mt on mt.id=m.meeting_type_id and mt.organization_id=m.organization_id
    where m.organization_id=p_org$q$);
  v_def := replace(v_def, $q$    case when b.status='not_held' then 'missed'$q$,
    $q$    case when b.extraordinary and b.status not in ('cancelled','postponed') then 'extraordinary'
         when b.status='not_held' then 'missed'$q$);
  v_def := replace(v_def, $q$    case when b.status in ('not_held','cancelled','postponed') then 0$q$,
    $q$    case when b.extraordinary or b.status in ('not_held','cancelled','postponed') then 0$q$);
  execute v_def;
end
$$;

-- 4. The follow-up centre counts extraordinary meetings apart and keeps them out of the cycle rhythm.
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('qarar_governance.oversight_council_core_v2'::regproc);
  if position($q$count(*) filter (where l.outcome='cancelled') cancelled,$q$ in v_def) = 0
     or position($q$filter (where l.outcome not in ('upcoming','cancelled'))$q$ in v_def) = 0
     or position($q$'cancelled', coalesce(s.cancelled, 0),$q$ in v_def) = 0 then
    raise exception 'oversight_council_core_v2 changed shape; review this migration';
  end if;
  v_def := replace(v_def, $q$count(*) filter (where l.outcome='cancelled') cancelled,$q$,
    $q$count(*) filter (where l.outcome='cancelled') cancelled, count(*) filter (where l.outcome='extraordinary') extraordinary,$q$);
  v_def := replace(v_def, $q$filter (where l.outcome not in ('upcoming','cancelled'))$q$,
    $q$filter (where l.outcome not in ('upcoming','cancelled','extraordinary'))$q$);
  v_def := replace(v_def, $q$'cancelled', coalesce(s.cancelled, 0),$q$,
    $q$'cancelled', coalesce(s.cancelled, 0), 'extraordinary', coalesce(s.extraordinary, 0),$q$);
  execute v_def;
end
$$;

notify pgrst,'reload schema';
commit;
