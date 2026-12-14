-- Academic titles (أ.، أ.د.، د.، م.…) as a managed reference list, a title per person, a council order per member, and a per-meeting
-- order override. The minutes print «title + name» and list attendees in this order. Approved minutes keep their frozen text.
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
begin;

create table qarar_iam.academic_titles(
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references qarar_core.organizations(id),
  label_ar text not null check (char_length(btrim(label_ar)) between 1 and 30),
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  unique (organization_id, label_ar));
alter table qarar_iam.academic_titles enable row level security;
create policy academic_titles_read on qarar_iam.academic_titles for select to authenticated
  using (organization_id = qarar_iam.current_organization_id());
grant select on qarar_iam.academic_titles to authenticated;
grant select, insert, update on qarar_iam.academic_titles to qarar_iam_executor;
grant select on qarar_iam.academic_titles to qarar_minutes_executor;
insert into qarar_iam.academic_titles(organization_id, label_ar, sort_order)
select o.id, t.label, t.ord from qarar_core.organizations o
cross join (values ('أ.د.', 1), ('أ.م.د.', 2), ('د.', 3), ('أ.', 4), ('م.', 5)) t(label, ord);

alter table qarar_iam.users add column academic_title_id uuid references qarar_iam.academic_titles(id) on delete restrict;
alter table qarar_iam.memberships add column display_order integer check (display_order is null or display_order > 0);
alter table qarar_meetings.meetings add column attendee_order_override uuid[];
grant update (academic_title_id) on qarar_iam.users to qarar_iam_executor;
grant update (display_order) on qarar_iam.memberships to qarar_iam_executor;
grant select on qarar_iam.academic_titles to qarar_meetings_executor;

-- The title the user holds, then the name: the single place the minutes build a display name.
create function qarar_minutes.display_name(p_user uuid)
returns text language sql stable security definer set search_path = pg_catalog as $$
  select coalesce(nullif(btrim(t.label_ar), '') || ' ', '') || u.full_name_ar
  from qarar_iam.users u left join qarar_iam.academic_titles t on t.id = u.academic_title_id where u.id = p_user
$$;

-- Chair, then rapporteur, then members by the meeting's own order if the secretary set one, else the council order, else by name.
create function qarar_minutes.attendee_sort_key(p_user uuid, p_meeting uuid)
returns integer language sql stable security definer set search_path = pg_catalog as $$
  select case mo.rk when 1 then 1 when 2 then 2 else 1000 + case when m.attendee_order_override is not null
      then coalesce(nullif(array_position(m.attendee_order_override, p_user), 0), 100000) else coalesce(mo.display_order, 100000) end end
  from qarar_meetings.meetings m
  cross join lateral (select coalesce(min(case rr.code when 'council_chair' then 1 when 'council_rapporteur' then 2 else 3 end), 3) rk,
      min(ms.display_order) display_order
    from qarar_iam.memberships ms join qarar_iam.roles rr on rr.id = ms.role_id
    where ms.organization_id = m.organization_id and ms.governance_unit_id = m.governance_unit_id and ms.user_id = p_user and ms.membership_status = 'active') mo
  where m.id = p_meeting
$$;
alter function qarar_minutes.display_name(uuid) owner to qarar_minutes_executor;
alter function qarar_minutes.attendee_sort_key(uuid, uuid) owner to qarar_minutes_executor;
revoke all on function qarar_minutes.display_name(uuid), qarar_minutes.attendee_sort_key(uuid, uuid) from public, anon, authenticated, service_role;

-- Administration -------------------------------------------------------------------------------------------------------------
create function qarar_iam.list_academic_titles_v2()
returns jsonb language sql stable security definer set search_path = pg_catalog as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'label_ar', t.label_ar, 'sort_order', t.sort_order, 'is_active', t.is_active,
    'user_count', (select count(*) from qarar_iam.users u where u.academic_title_id = t.id)) order by t.sort_order, t.label_ar), '[]'::jsonb)
  from qarar_iam.academic_titles t where t.organization_id = qarar_iam.current_organization_id()
$$;

create function qarar_iam.list_user_academic_titles_v2()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
begin
  if auth.uid() is null or not qarar_iam.is_system_admin() then raise exception using errcode = '42501', message = 'عرض ألقاب المستخدمين من اختصاص مدير النظام.'; end if;
  return coalesce((select jsonb_object_agg(u.id::text, u.academic_title_id) from qarar_iam.users u
    where u.organization_id = qarar_iam.current_organization_id() and u.academic_title_id is not null), '{}'::jsonb);
end $$;

create function qarar_iam.save_academic_title_v2(p_title_id uuid, p_label_ar text, p_sort_order integer, p_is_active boolean)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog as $$
declare o uuid := qarar_iam.current_organization_id(); v_label text := btrim(coalesce(p_label_ar, '')); r qarar_iam.academic_titles%rowtype;
begin
  if auth.uid() is null or not qarar_iam.is_system_admin() then raise exception using errcode = '42501', message = 'إدارة الألقاب من اختصاص مدير النظام.'; end if;
  if char_length(v_label) not between 1 and 30 then raise exception using errcode = '22023', message = 'اكتب اللقب من حرف إلى 30 حرفاً.'; end if;
  if exists (select 1 from qarar_iam.academic_titles where organization_id = o and label_ar = v_label and id is distinct from p_title_id) then
    raise exception using errcode = '23505', message = 'يوجد لقب بالنص نفسه.';
  end if;
  if p_title_id is null then
    insert into qarar_iam.academic_titles(organization_id, label_ar, sort_order, is_active)
    values (o, v_label, coalesce(p_sort_order, (select coalesce(max(sort_order), 0) + 1 from qarar_iam.academic_titles where organization_id = o)), coalesce(p_is_active, true))
    returning * into r;
    perform qarar_audit.append_audit_log(o, 'iam.academic_title.create', 'academic_titles', r.id, jsonb_build_object('label_ar', r.label_ar));
  else
    update qarar_iam.academic_titles set label_ar = v_label, sort_order = coalesce(p_sort_order, sort_order), is_active = coalesce(p_is_active, is_active),
      updated_at = clock_timestamp() where id = p_title_id and organization_id = o returning * into r;
    if r.id is null then raise exception using errcode = 'P0002', message = 'تعذر العثور على اللقب.'; end if;
    perform qarar_audit.append_audit_log(o, 'iam.academic_title.update', 'academic_titles', r.id, jsonb_build_object('label_ar', r.label_ar, 'is_active', r.is_active));
  end if;
  return jsonb_build_object('id', r.id, 'label_ar', r.label_ar, 'sort_order', r.sort_order, 'is_active', r.is_active);
end $$;

create function qarar_iam.set_user_academic_title_v2(p_user_id uuid, p_title_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog as $$
declare o uuid := qarar_iam.current_organization_id();
begin
  if auth.uid() is null or not qarar_iam.is_system_admin() then raise exception using errcode = '42501', message = 'تحديد اللقب من اختصاص مدير النظام.'; end if;
  if not exists (select 1 from qarar_iam.users where id = p_user_id and organization_id = o) then
    raise exception using errcode = 'P0002', message = 'تعذر العثور على المستخدم.'; end if;
  if p_title_id is not null and not exists (select 1 from qarar_iam.academic_titles where id = p_title_id and organization_id = o and is_active) then
    raise exception using errcode = '22023', message = 'اللقب غير متاح.'; end if;
  update qarar_iam.users set academic_title_id = p_title_id, updated_at = clock_timestamp() where id = p_user_id;
  perform qarar_audit.append_audit_log(o, 'iam.user.academic_title', 'users', p_user_id, jsonb_build_object('academic_title_id', p_title_id));
  return jsonb_build_object('user_id', p_user_id, 'academic_title_id', p_title_id);
end $$;

-- The council's own order: chair, rapporteur and the unit's managers set it; one position per person.
create function qarar_iam.set_member_display_order_v2(p_unit_id uuid, p_ordered_user_ids uuid[])
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog as $$
declare o uuid := qarar_iam.current_organization_id(); v_n integer := coalesce(cardinality(p_ordered_user_ids), 0);
begin
  if auth.uid() is null or not (qarar_iam.has_unit_role_code(p_unit_id, array['council_chair', 'council_rapporteur'])
      or qarar_iam.has_permission('governance.memberships.manage', p_unit_id)) then
    raise exception using errcode = '42501', message = 'ترتيب الأعضاء من اختصاص رئيس المجلس ومقرره ومدير المجلس.'; end if;
  if v_n <> (select count(distinct x) from unnest(p_ordered_user_ids) x) then
    raise exception using errcode = '22023', message = 'تكرر عضو في الترتيب.'; end if;
  if exists (select 1 from unnest(p_ordered_user_ids) x where not exists (select 1 from qarar_iam.memberships ms
      where ms.organization_id = o and ms.governance_unit_id = p_unit_id and ms.user_id = x and ms.membership_status = 'active')) then
    raise exception using errcode = '22023', message = 'الترتيب يحوي من ليس عضواً في المجلس.'; end if;
  update qarar_iam.memberships ms set display_order = null where ms.organization_id = o and ms.governance_unit_id = p_unit_id;
  update qarar_iam.memberships ms set display_order = p.pos from unnest(p_ordered_user_ids) with ordinality p(uid, pos)
    where ms.organization_id = o and ms.governance_unit_id = p_unit_id and ms.user_id = p.uid and ms.membership_status = 'active';
  perform qarar_audit.append_audit_log(o, 'iam.council.member_order', 'governance_units', p_unit_id, jsonb_build_object('count', v_n));
  return jsonb_build_object('unit_id', p_unit_id, 'count', v_n);
end $$;

-- A meeting's own order, before the minutes are approved. An empty list returns to the council order.
create function qarar_meetings.set_meeting_attendee_order_v2(p_meeting_id uuid, p_ordered_user_ids uuid[])
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog as $$
declare o uuid := qarar_iam.current_organization_id(); m qarar_meetings.meetings%rowtype; v_n integer := coalesce(cardinality(p_ordered_user_ids), 0);
begin
  select * into m from qarar_meetings.meetings where id = p_meeting_id and organization_id = o for update;
  if m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if auth.uid() is null or not qarar_iam.has_unit_role_code(m.governance_unit_id, array['council_chair', 'council_rapporteur']) then
    raise exception using errcode = '42501', message = 'ترتيب الأعضاء في المحضر من اختصاص رئيس المجلس ومقرره.'; end if;
  if exists (select 1 from qarar_minutes.meeting_minutes where meeting_id = m.id and status = 'approved') then
    raise exception using errcode = '23514', message = 'المحضر معتمد ولا يمكن تغيير ترتيب الأعضاء فيه.'; end if;
  if v_n <> (select count(distinct x) from unnest(p_ordered_user_ids) x) then
    raise exception using errcode = '22023', message = 'تكرر عضو في الترتيب.'; end if;
  update qarar_meetings.meetings set attendee_order_override = case when v_n = 0 then null else p_ordered_user_ids end, updated_at = clock_timestamp() where id = m.id;
  perform qarar_audit.append_audit_log(o, 'meetings.attendee_order.set', 'meetings', m.id, jsonb_build_object('count', v_n));
  return jsonb_build_object('meeting_id', m.id, 'count', v_n);
end $$;

-- Registration, ownership and the api_v2 facade --------------------------------------------------------------------------------
do $reg$
declare f record;
begin
  for f in select * from (values
    ('list_academic_titles_v2', '', false, 'qarar_iam'),
    ('list_user_academic_titles_v2', '', false, 'qarar_iam'),
    ('save_academic_title_v2', 'p_title_id uuid, p_label_ar text, p_sort_order integer, p_is_active boolean', true, 'qarar_iam'),
    ('set_user_academic_title_v2', 'p_user_id uuid, p_title_id uuid', true, 'qarar_iam'),
    ('set_member_display_order_v2', 'p_unit_id uuid, p_ordered_user_ids uuid[]', true, 'qarar_iam'),
    ('set_meeting_attendee_order_v2', 'p_meeting_id uuid, p_ordered_user_ids uuid[]', true, 'qarar_meetings')) t(name, args, w, sch)
  loop
    execute format('alter function %I.%I(%s) owner to %I', f.sch, f.name, (select string_agg(split_part(trim(a), ' ', 2), ',') from unnest(string_to_array(nullif(f.args, ''), ',')) a), f.sch || '_executor');
    execute format('revoke all on function %I.%I(%s) from public, anon, authenticated, service_role', f.sch, f.name, (select string_agg(split_part(trim(a), ' ', 2), ',') from unnest(string_to_array(nullif(f.args, ''), ',')) a));
    execute format('grant execute on function %I.%I(%s) to qarar_api_executor', f.sch, f.name, (select string_agg(split_part(trim(a), ' ', 2), ',') from unnest(string_to_array(nullif(f.args, ''), ',')) a));
    execute format('create function api_v2.%I(%s) returns jsonb language sql %s security definer set search_path = pg_catalog as $b$ select %I.%I(%s) $b$',
      f.name, f.args, case when f.w then 'volatile' else 'stable' end, f.sch, f.name,
      (select coalesce(string_agg('$' || i, ', '), '') from generate_series(1, cardinality(string_to_array(nullif(f.args, ''), ','))) i));
    execute format('alter function api_v2.%I(%s) owner to qarar_api_executor', f.name, (select string_agg(split_part(trim(a), ' ', 2), ',') from unnest(string_to_array(nullif(f.args, ''), ',')) a));
    execute format('revoke all on function api_v2.%I(%s) from public, anon, service_role', f.name, (select string_agg(split_part(trim(a), ' ', 2), ',') from unnest(string_to_array(nullif(f.args, ''), ',')) a));
    execute format('grant execute on function api_v2.%I(%s) to authenticated', f.name, (select string_agg(split_part(trim(a), ' ', 2), ',') from unnest(string_to_array(nullif(f.args, ''), ',')) a));
    insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), case f.sch when 'qarar_iam' then 'iam' else 'meetings' end, f.sch, false from pg_proc p
    where p.pronamespace = f.sch::regnamespace and p.proname = f.name on conflict (function_oid) do nothing;
    insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
    values ('v2', f.name, f.sch, f.name, f.args, case f.sch when 'qarar_iam' then 'iam' else 'meetings' end, 'authenticated');
  end loop;
end $reg$;

-- The minutes: title + name, attendees in the council/meeting order.
CREATE OR REPLACE FUNCTION qarar_minutes.generate_meeting_minutes_draft(p_meeting_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_content text := '';
  v_result jsonb;
  v_assignments jsonb;
  v_opening qarar_attendance.meeting_session_openings%rowtype;
  v_confirmation_label text;
  v_unit text;
  v_chair text;
  v_notices text;
  v_outline jsonb;
  v_row jsonb;
  v_section integer := 0;
  v_decision qarar_decisions.decisions%rowtype;
  v_notes text;
  v_previous record;
  v_text text;
  v_executors text;
  v_agenda_table text := E'| المحور | الرقم | الموضوع |\n| --- | --- | --- |\n';
  v_results text := '';
  v_last_section integer := 0;
  v_first_in_section boolean;
begin
  select * into v_m from qarar_meetings.meetings
  where id=p_meeting_id and organization_id=qarar_iam.current_organization_id();
  if v_m.id is null then raise exception 'الاجتماع غير موجود.' using errcode='P0002';end if;
  if not qarar_attendance.can_operate_live_meeting(v_m.id) then raise exception 'يُعدّ المحضر رئيس المجلس أو مقرره أو مدير الاجتماع.' using errcode='42501', detail='minutes.operate denied'; end if;
  if v_m.status<>'waiting_for_minutes' then
    raise exception 'لا يمكن توليد مسودة المحضر قبل انتهاء الجلسة.' using errcode='23514';
  end if;
  select * into v_opening from qarar_attendance.meeting_session_openings
  where organization_id=v_m.organization_id and meeting_id=v_m.id;
  select case when u.is_system_admin then 'مسؤول النظام' else 'رئيس المجلس' end into v_confirmation_label
  from qarar_iam.users u where u.organization_id=v_m.organization_id and u.id=v_opening.opened_by_user_id;
  v_confirmation_label:=coalesce(v_confirmation_label,'رئيس المجلس');
  select name_ar into v_unit from qarar_core.governance_units where id=v_m.governance_unit_id;
  -- The chair as the university writes it: name (with the academic title the user profile holds), job title, then the council role.
  select qarar_minutes.display_name(u.id)||coalesce(' '||nullif(btrim(coalesce(nullif(btrim(u.job_title),''),nullif(btrim(ms.membership_title),''))),'')||' – '||r.name_ar,' '||r.name_ar)
  into v_chair
  from qarar_iam.memberships ms join qarar_iam.roles r on r.id=ms.role_id join qarar_iam.users u on u.id=ms.user_id
  where ms.organization_id=v_m.organization_id and ms.governance_unit_id=v_m.governance_unit_id and r.code='council_chair' and ms.membership_status='active'
  order by ms.start_date desc limit 1;
  -- Notices close the minutes, above the signatures, instead of opening them.
  v_notices:=concat_ws(E'\n\n',
    case when v_m.quorum_continuation is not null then 'تنبيه: انعقد الاجتماع واتُخذت قراراته بنصاب غير مكتمل. السبب: '||(v_m.quorum_continuation->>'reason') end,
    case v_opening.timing_status
      when 'early' then 'تنبيه: بدأت الجلسة مبكرًا بتأكيد '||v_confirmation_label||'، قبل الموعد بـ '||v_opening.difference_minutes||' دقيقة.'
      when 'late' then 'تنبيه: بدأت الجلسة متأخرًا بتأكيد '||v_confirmation_label||'، بعد نهاية الموعد بـ '||v_opening.difference_minutes||' دقيقة.'
    end);
  v_assignments:=qarar_meetings.minutes_assignment_lines(v_m.id,v_m.organization_id);
  v_outline:=qarar_meetings.minutes_agenda_outline(v_m.id,v_m.organization_id);

  v_content:=concat_ws(E'\n\n',
    '# محضر '||v_m.title_ar,
    '- **الزمان:** '||qarar_minutes.arabic_long_date(v_m.scheduled_date)||coalesce(' من الساعة '||substr(v_m.start_time::text,1,5)||' إلى '||substr(v_m.end_time::text,1,5),'')||E'\n- **المكان:** '||coalesce(v_m.location_details,v_m.location_type),
    'عقد '||coalesce(v_unit,'المجلس')||' جلسته '||v_m.title_ar||' '||qarar_minutes.arabic_long_date(v_m.scheduled_date)||' في تمام الساعة '||substr(v_m.start_time::text,1,5)||coalesce(' برئاسة الأخ '||v_chair,'')||' وبحضور الأعضاء التالية أسماؤهم:',
    E'| م | الاسم | الصفة |\n| --- | --- | --- |\n'||coalesce((
      select string_agg('| '||n||' | '||full_name_ar||' | '||role_name||' |',E'\n' order by n)
      from (select row_number() over (order by qarar_minutes.attendee_sort_key(u.id,v_m.id),u.full_name_ar)::integer n, qarar_minutes.display_name(u.id) full_name_ar,
              qarar_minutes.attendee_capacity(u.id,v_m.governance_unit_id,v_m.organization_id) role_name
            from qarar_attendance.attendance_records ar join qarar_iam.users u on u.id=ar.user_id
            where ar.meeting_id=v_m.id and ar.attendance_status in ('present','late','remote')) x),'| 1 | لا يوجد حضور موثق. | |'),
    case when exists(select 1 from qarar_attendance.attendance_records ar where ar.meeting_id=v_m.id and ar.attendance_status='excused')
      then E'وقد تغيّب بعذر كلٌّ من:\n\n| م | الاسم | الصفة |\n| --- | --- | --- |\n'||(
        select string_agg('| '||n||' | '||full_name_ar||' | '||role_name||' |',E'\n' order by n)
        from (select row_number() over (order by qarar_minutes.attendee_sort_key(u.id,v_m.id),u.full_name_ar)::integer n, qarar_minutes.display_name(u.id) full_name_ar,
                qarar_minutes.attendee_capacity(u.id,v_m.governance_unit_id,v_m.organization_id) role_name
              from qarar_attendance.attendance_records ar join qarar_iam.users u on u.id=ar.user_id
              where ar.meeting_id=v_m.id and ar.attendance_status='excused') y) end,
    'وقد استهل الأخ رئيس المجلس الاجتماع بسم الله الرحمن الرحيم ورحّب بالأعضاء الحاضرين، ثم استعرض جدول الأعمال كما يلي:');

  for v_row in select * from jsonb_array_elements(v_outline) loop
    v_first_in_section := (v_row->>'section_no')::integer is distinct from v_last_section;
    if v_first_in_section then v_last_section := (v_row->>'section_no')::integer; end if;
    v_agenda_table := v_agenda_table||'| '||case when v_first_in_section then qarar_minutes.arabic_ordinal((v_row->>'section_no')::integer,true)||': '||(v_row->>'section_name') else '' end||' | '||(v_row->>'item_no')||' | '||
      case when v_row->>'kind'='opening' then case v_row->>'item_key' when 'agenda_approval' then 'قراءة وإقرار جدول الأعمال.' when 'previous_minutes_approval' then 'قراءة وإقرار المحضر السابق.' else 'متابعة تنفيذ القرارات السابقة.' end
        else (v_row->>'title_ar') end||E' |\n';
  end loop;
  v_content := v_content||E'\n\n'||v_agenda_table||E'\n## النتائج والقرارات\n\nوقد ناقش المجلس المواضيع المدرجة في جدول أعماله واتخذ إزاءها القرارات اللازمة كما يلي:';

  v_last_section := 0;
  for v_row in select * from jsonb_array_elements(v_outline) loop
    if (v_row->>'section_no')::integer is distinct from v_last_section then
      v_last_section := (v_row->>'section_no')::integer;
      v_results := v_results||E'\n\n### '||qarar_minutes.arabic_ordinal(v_last_section,true)||': '||(v_row->>'section_name');
    end if;
    v_results := v_results||E'\n\n**الموضوع '||qarar_minutes.arabic_ordinal((v_row->>'item_no')::integer,false)||':** ';
    if v_row->>'kind'='opening' then
      if v_row->>'item_key'='agenda_approval' then
        v_results := v_results||E'مناقشة وإقرار جدول الأعمال.\n\n**الحيثيات:** اطلع المجلس على جدول الأعمال المقترح.\n\n**القرار ('||(v_row->>'item_no')||'):** '||
          case when v_row->>'status'='done' then coalesce(nullif(v_row->>'resolution_text',''),'الموافقة على جدول الأعمال.') else 'لم يُسجَّل إقرار جدول الأعمال أثناء الاجتماع.' end;
      elsif v_row->>'item_key'='previous_minutes_approval' then
        select m.meeting_no, m.scheduled_date into v_previous from qarar_meetings.meetings m
         where m.governance_unit_id=v_m.governance_unit_id and m.organization_id=v_m.organization_id and m.id<>v_m.id
           and m.status in ('closed','archived') and m.scheduled_date<=v_m.scheduled_date order by m.scheduled_date desc, m.created_at desc limit 1;
        v_text := case when v_previous.meeting_no is null then 'لا يوجد محضر سابق لهذا المجلس في النظام.' else 'محضر اجتماع المجلس رقم ('||v_previous.meeting_no||') بتاريخ '||v_previous.scheduled_date::text||'.' end;
        v_results := v_results||E'مناقشة وإقرار المحضر السابق.\n\n**الحيثيات:** استعرض المجلس '||v_text||E'\n\n**القرار ('||(v_row->>'item_no')||'):** '||
          case when v_row->>'status'='done' and nullif(v_row->>'resolution_text','') is not null then v_row->>'resolution_text' when v_previous.meeting_no is null then 'لا يوجد محضر سابق للإقرار.' when v_row->>'status'='done' then 'إقرار '||v_text else 'لم يُسجَّل إقرار المحضر السابق أثناء الاجتماع.' end;
      else
        v_results := v_results||E'متابعة تنفيذ القرارات السابقة.\n\n**الحيثيات:** تابع المجلس تنفيذ القرارات الصادرة في الاجتماعات السابقة.\n\n**القرار ('||(v_row->>'item_no')||'):** '||
          case when v_row->>'status'='done' then coalesce(nullif(v_row->>'resolution_text',''),'أُحيط المجلس علماً بمتابعة تنفيذ القرارات السابقة.') else 'لم تُسجَّل متابعة تنفيذ القرارات السابقة أثناء الاجتماع.' end;
      end if;
    else
      select * into v_decision from qarar_decisions.decisions d where d.agenda_item_id=(v_row->>'agenda_item_id')::uuid limit 1;
      select nullif(discussion_notes,'') into v_notes from qarar_meetings.agenda_items where id=(v_row->>'agenda_item_id')::uuid;
      v_results := v_results||(v_row->>'title_ar')||E'\n\n**الحيثيات:** '||coalesce(v_notes,'لم يسجل ملخص للمناقشة.')||
        case when v_decision.id is not null then E'\n\n**القرار ('||(v_row->>'item_no')||'):** '||v_decision.decision_text
             when v_row->>'status'='postponed' then E'\n\n**القرار ('||(v_row->>'item_no')||'):** أُجّل الموضوع.' else '' end;
      select string_agg(E'- تكليف: '||(line->>'title_ar')||'. المكلَّف: '||coalesce(line->>'assignee_ar','غير محدد')||
        '. المتابع: '||coalesce(line->>'follow_up_ar','غير محدد')||case when line->>'due_date' is null then '. بلا موعد إنجاز محدد'
        else '. المدة: '||(line->>'duration_days')||' يوماً، حتى '||(line->>'due_date') end||
        case when (line->>'requires_evidence')::boolean then '. يتطلب أدلة إنجاز' else '' end||'.',E'\n' order by ord),
        string_agg(distinct coalesce(line->>'assignee_ar','غير محدد'),'، ')
      into v_text, v_executors
      from jsonb_array_elements(v_assignments) with ordinality as lines(line,ord) where line->>'agenda_item_id'=v_row->>'agenda_item_id';
      if v_text is not null then v_results := v_results||E'\n\n'||v_text||E'\n\n**جهة التنفيذ:** '||v_executors; end if;
    end if;
  end loop;
  v_content := E'qarar:markdown:v1\n'||v_content||v_results||coalesce(E'\n\nهذا وقد أنهى المجلس اجتماعه عند الساعة '||substr(v_m.end_time::text,1,5)||' من اليوم ذاته.',E'\n\nهذا وقد أنهى المجلس اجتماعه.')||coalesce(E'\n\n'||nullif(v_notices,''),'');
  v_result:=qarar_minutes.save_meeting_minutes_draft(v_m.id,v_content,null);
  update qarar_minutes.meeting_minutes set status='generated',generated_by_ai=false,generated_at=clock_timestamp()
  where id=(v_result->>'id')::uuid;
  return v_result||jsonb_build_object('status','generated','content_draft',v_content);
end $function$;

notify pgrst, 'reload schema';
commit;
