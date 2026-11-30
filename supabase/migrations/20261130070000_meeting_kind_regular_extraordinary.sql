-- A meeting is either regular (in the council's plan cycle) or extraordinary (an emergency meeting outside
-- the plan cycle). Whether an agenda item is governed belongs to the topic added, not to the meeting, so
-- the meeting-level governance choice is retired: every meeting accepts route topics and direct topics.
-- Owner decision: 30 November 2026.
-- Impact map: docs/engineering/impact/MEETING_KIND_REGULAR_EXTRAORDINARY_AR.md
begin;

alter table qarar_meetings.meeting_types
  add column kind text not null default 'regular',
  add constraint meeting_types_kind_check check (kind in ('regular', 'extraordinary'));

-- Every organization gets the extraordinary type once; an existing one is kept as it is.
insert into qarar_meetings.meeting_types(organization_id, code, name_ar, name_en, description, is_active, kind)
select o.id, 'extraordinary', 'اجتماع استثنائي', 'Extraordinary meeting',
  'اجتماع طارئ خارج خطة دورة المجلس، بسبب مكتوب.', true, 'extraordinary'
from qarar_core.organizations o
where not exists (select 1 from qarar_meetings.meeting_types t where t.organization_id = o.id and t.kind = 'extraordinary')
  and not exists (select 1 from qarar_meetings.meeting_types t where t.organization_id = o.id and t.code = 'extraordinary');
update qarar_meetings.meeting_types set kind = 'extraordinary' where code = 'extraordinary';

-- Retire the meeting-level governance choice: a custom meeting now also accepts route topics.
with unified as (
  update qarar_meetings.meetings set governance_mode = 'governed', updated_at = clock_timestamp()
  where governance_mode <> 'governed'
  returning id, organization_id
)
insert into qarar_audit.audit_logs(organization_id, actor_user_id, action, entity_type, entity_id, metadata)
select organization_id, null, 'meetings.governance_mode.unified', 'meetings', id,
  jsonb_build_object('previous_governance_mode', 'custom', 'governance_mode', 'governed',
    'migration', '20261130070000_meeting_kind_regular_extraordinary')
from unified;
alter table qarar_meetings.meetings
  add constraint meetings_single_governance_mode check (governance_mode = 'governed');

create or replace function qarar_meetings.save_meeting_with_quorum(p_action text, p_values jsonb, p_quorum_percentage integer default null::integer)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog'
as $function$
declare result jsonb;entry jsonb;m qarar_meetings.meetings%rowtype;
  percentage integer:=coalesce(p_quorum_percentage,51);ids uuid[];meeting_id uuid;
  -- Retired choice: every meeting accepts route and direct topics. Callers that still send it are accepted.
  v_mode text:='governed';
  v_kind text;v_current_kind text;
  v_reason text:=nullif(btrim(coalesce(p_values->>'p_extraordinary_reason','')),'');
begin
  if jsonb_typeof(p_values) is distinct from 'object' or p_action is null or p_action not in('create','series','update') then
    raise exception using errcode='22023',message='بيانات حفظ الاجتماع غير صالحة.';
  end if;
  if percentage not between 1 and 100 then raise exception using errcode='22023',message='نسبة النصاب يجب أن تكون عددًا صحيحًا بين 1 و100.';end if;
  select kind into v_kind from qarar_meetings.meeting_types
  where id=nullif(p_values->>'p_meeting_type_id','')::uuid and organization_id=qarar_iam.current_organization_id();
  if p_action='update' then
    select * into m from qarar_meetings.meetings where id=(p_values->>'p_meeting_id')::uuid
      and organization_id=qarar_iam.current_organization_id() for update;
    if m.id is null then raise exception using errcode='P0002',message='الاجتماع غير موجود.';end if;
    perform qarar_iam.assert_permission('meetings.manage',m.governance_unit_id);
    if m.status not in('draft','scheduled') or m.attendance_locked_at is not null then
      raise exception using errcode='23514',message='لا يمكن تعديل النصاب بعد بدء الجلسة أو تثبيت الحضور.';
    end if;
    select kind into v_current_kind from qarar_meetings.meeting_types where id=m.meeting_type_id and organization_id=m.organization_id;
    if v_kind is not null and v_kind is distinct from coalesce(v_current_kind,'regular') then
      raise exception using errcode='23514',message='لا يتغير نوع الاجتماع بين محوكم واستثنائي بعد إنشائه؛ أنشئ اجتماعًا جديدًا بالنوع المطلوب.';
    end if;
    result:=qarar_meetings.update_meeting(m.id,p_values->>'p_title_ar',(p_values->>'p_scheduled_date')::date,
      nullif(p_values->>'p_start_time','')::time,nullif(p_values->>'p_end_time','')::time,
      coalesce(p_values->>'p_location_type','onsite'),p_values->>'p_location_details',p_values->>'p_title_en',
      (p_values->>'p_meeting_type_id')::uuid,(p_values->>'p_expected_updated_at')::timestamptz);
    ids:=array[m.id];
  elsif p_action='create' then
    if v_kind='extraordinary' and char_length(coalesce(v_reason,''))<5 then
      raise exception using errcode='22023',message='اكتب سبب انعقاد الاجتماع الاستثنائي خارج خطة الدورة (5 أحرف على الأقل).';
    end if;
    result:=qarar_meetings.create_meeting((p_values->>'p_governance_unit_id')::uuid,(p_values->>'p_meeting_type_id')::uuid,
      p_values->>'p_title_ar',(p_values->>'p_scheduled_date')::date,nullif(p_values->>'p_start_time','')::time,
      nullif(p_values->>'p_end_time','')::time,coalesce(p_values->>'p_location_type','onsite'),
      p_values->>'p_location_details',p_values->>'p_title_en',(p_values->>'p_client_request_id')::uuid);
    if coalesce((result->>'idempotent_replay')::boolean,false) then
      select * into m from qarar_meetings.meetings where id=(result->>'id')::uuid and organization_id=qarar_iam.current_organization_id();
      if m.quorum_percentage<>percentage then
        raise exception using errcode='PT409',message='سبق حفظ هذا الاجتماع بإعدادات مختلفة؛ افتحه للتعديل.';
      end if;
      return result||jsonb_build_object('quorum_percentage',percentage,'governance_mode',v_mode,'meeting_kind',coalesce(v_kind,'regular'));
    end if;
    ids:=array[(result->>'id')::uuid];
  else
    if v_kind='extraordinary' then
      raise exception using errcode='22023',message='الاجتماع الاستثنائي اجتماع واحد طارئ؛ لا يُنشأ كسلسلة دورية.';
    end if;
    result:=qarar_meetings.create_meeting_series((p_values->>'p_governance_unit_id')::uuid,(p_values->>'p_meeting_type_id')::uuid,
      p_values->>'p_title_ar',(p_values->>'p_first_date')::date,nullif(p_values->>'p_start_time','')::time,
      nullif(p_values->>'p_end_time','')::time,coalesce(p_values->>'p_location_type','onsite'),p_values->>'p_location_details',
      p_values->>'p_frequency',(p_values->>'p_interval_count')::integer,(p_values->>'p_occurrence_count')::integer);
    for entry in select value from jsonb_array_elements(result->'occurrences') loop ids:=array_append(ids,(entry->>'id')::uuid);end loop;
  end if;
  foreach meeting_id in array ids loop
    select * into m from qarar_meetings.meetings where id=meeting_id and organization_id=qarar_iam.current_organization_id() for update;
    update qarar_meetings.meetings set quorum_percentage=percentage,governance_mode=v_mode,
      schedule_exception_reason=case when p_action='create' and v_kind='extraordinary' then v_reason else schedule_exception_reason end
    where id=m.id and organization_id=m.organization_id;
    perform qarar_audit.append_audit_log(m.organization_id,'meetings.configuration.set','meetings',m.id,
      jsonb_build_object('previous_quorum_percentage',m.quorum_percentage,'quorum_percentage',percentage,
        'previous_governance_mode',m.governance_mode,'governance_mode',v_mode,'meeting_kind',coalesce(v_kind,'regular')));
    perform qarar_audit.append_audit_log(m.organization_id,'meetings.quorum.set','meetings',m.id,
      jsonb_build_object('previous_percentage',m.quorum_percentage,'quorum_percentage',percentage));
  end loop;
  if p_action='update' then return qarar_meetings.get_meeting_detail(m.id);end if;
  return result||jsonb_build_object('quorum_percentage',percentage,'governance_mode',v_mode,'meeting_kind',coalesce(v_kind,'regular'));
end;
$function$;

create or replace function qarar_meetings.get_meeting_detail(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog'
as $function$
declare
  v_detail jsonb;
  v_unit_id uuid;
  v_can_manage_agenda boolean:=false;
  v_can_view_delivery boolean:=false;
  v_type record;
begin
  v_detail:=qarar_meetings.get_meeting_detail_before_invitation_visibility(p_meeting_id);
  v_unit_id:=nullif(v_detail->>'governance_unit_id','')::uuid;
  v_can_manage_agenda:=coalesce((v_detail#>>'{capabilities,can_manage_agenda}')::boolean,false);
  v_can_view_delivery:=qarar_iam.is_system_admin()
    or (v_unit_id is not null and qarar_iam.has_unit_role_code(
      v_unit_id,
      array['council_chair','council_rapporteur']
    ));

  v_detail:=jsonb_set(
    v_detail,
    '{capabilities,can_view_invitation_delivery}',
    to_jsonb(v_can_view_delivery),
    true
  );
  -- Editing the discussion instructions follows the same contextual agenda
  -- authority as adding, removing and ordering agenda items. This includes both
  -- chair and rapporteur, not the chair alone.
  v_detail:=jsonb_set(
    v_detail,
    '{capabilities,can_edit_topic_instructions}',
    to_jsonb(v_can_manage_agenda),
    true
  );

  if not v_can_view_delivery then
    v_detail:=v_detail-'invitation_summary';
  end if;

  -- Regular (in the plan cycle) or extraordinary (an emergency meeting outside it).
  select t.kind, t.name_ar into v_type
  from qarar_meetings.meetings m
  join qarar_meetings.meeting_types t on t.id=m.meeting_type_id and t.organization_id=m.organization_id
  where m.id=p_meeting_id and m.organization_id=qarar_iam.current_organization_id();
  return v_detail||jsonb_build_object('meeting_kind',coalesce(v_type.kind,'regular'),'meeting_type_name_ar',v_type.name_ar);
end;
$function$;

create or replace function qarar_meetings.search_meetings_v2(p_query text, p_stage text, p_unit_id uuid, p_from_date date, p_to_date date, p_limit integer, p_offset integer)
returns jsonb language plpgsql stable security definer set search_path to 'pg_catalog'
as $function$
declare result jsonb;
begin
  result:=qarar_meetings.search_meetings_v2_before_unit_status(
    p_query,p_stage,p_unit_id,p_from_date,p_to_date,p_limit,p_offset
  );
  return jsonb_set(result,'{items}',coalesce((
    select jsonb_agg(entry.item||jsonb_build_object('governance_unit_status',unit.status,
      'meeting_kind',coalesce(kind.kind,'regular')) order by entry.position)
    from jsonb_array_elements(result->'items') with ordinality entry(item, position)
    left join qarar_core.governance_units unit
      on unit.id=(entry.item->>'governance_unit_id')::uuid
      and unit.organization_id=qarar_iam.current_organization_id()
    left join lateral (
      select t.kind from qarar_meetings.meetings m
      join qarar_meetings.meeting_types t on t.id=m.meeting_type_id and t.organization_id=m.organization_id
      where m.id=(entry.item->>'id')::uuid and m.organization_id=qarar_iam.current_organization_id()
    ) kind on true
  ),'[]'::jsonb),true);
end;
$function$;

-- The creation form chooses a meeting by its kind, so the options carry it.
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('qarar_meetings.get_sprint02_form_options'::regproc);
  -- Only the meeting-types list: the referral-units list has the same leading keys.
  if position($q$'id',id,'code',code,'name_ar',name_ar,'name_en',name_en
      ) order by name_ar)
      from qarar_meetings.meeting_types$q$ in v_def) = 0 then
    raise exception 'get_sprint02_form_options changed shape; review this migration';
  end if;
  execute replace(v_def, $q$'id',id,'code',code,'name_ar',name_ar,'name_en',name_en
      ) order by name_ar)
      from qarar_meetings.meeting_types$q$,
    $q$'id',id,'code',code,'name_ar',name_ar,'name_en',name_en,'kind',kind
      ) order by name_ar)
      from qarar_meetings.meeting_types$q$);
end
$$;

notify pgrst,'reload schema';
commit;
