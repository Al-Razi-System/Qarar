-- The attendance tables list the chair first, then the rapporteur, then the members, each with their real capacity (job title,
-- and the chair's or rapporteur's council role) instead of the role of the membership the attendance happened to be recorded under
-- (a chair who is also a plain member showed as "عضو المجلس"). The opening line follows the university wording "وقد استهل الأخ رئيس المجلس".
-- Forward-only follow-up of 20261206220000. Approved minutes are immutable and keep their text.
-- Impact map: docs/engineering/impact/MEETING_MINUTES_UNIVERSITY_LAYOUT_20261206_AR.md
begin;

create function qarar_minutes.attendee_rank(p_user uuid, p_unit uuid, p_org uuid)
returns integer language sql stable security definer set search_path = pg_catalog as $$
  select coalesce(min(case r.code when 'council_chair' then 1 when 'council_rapporteur' then 2 else 3 end), 3)
  from qarar_iam.memberships ms join qarar_iam.roles r on r.id = ms.role_id
  where ms.organization_id = p_org and ms.governance_unit_id = p_unit and ms.user_id = p_user and ms.membership_status = 'active'
$$;

-- The capacity column: the person's job title, then the council role when it is the chair's or the rapporteur's.
create function qarar_minutes.attendee_capacity(p_user uuid, p_unit uuid, p_org uuid)
returns text language sql stable security definer set search_path = pg_catalog as $$
  with top as (
    select r.name_ar, r.code from qarar_iam.memberships ms join qarar_iam.roles r on r.id = ms.role_id
    where ms.organization_id = p_org and ms.governance_unit_id = p_unit and ms.user_id = p_user and ms.membership_status = 'active'
    order by case r.code when 'council_chair' then 1 when 'council_rapporteur' then 2 else 3 end limit 1)
  select case
    when (select code from top) in ('council_chair', 'council_rapporteur') then coalesce(nullif(btrim(u.job_title), '') || ' – ', '') || (select name_ar from top)
    else coalesce(nullif(btrim(u.job_title), ''), (select name_ar from top), 'عضو') end
  from qarar_iam.users u where u.id = p_user and u.organization_id = p_org
$$;
alter function qarar_minutes.attendee_rank(uuid, uuid, uuid) owner to qarar_minutes_executor;
alter function qarar_minutes.attendee_capacity(uuid, uuid, uuid) owner to qarar_minutes_executor;
revoke all on function qarar_minutes.attendee_rank(uuid, uuid, uuid), qarar_minutes.attendee_capacity(uuid, uuid, uuid) from public, anon, authenticated, service_role;

create or replace function qarar_minutes.generate_meeting_minutes_draft(p_meeting_id uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog', 'public' as $function$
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
  select u.full_name_ar||coalesce(' '||nullif(btrim(coalesce(nullif(btrim(u.job_title),''),nullif(btrim(ms.membership_title),''))),'')||' – '||r.name_ar,' '||r.name_ar)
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
      from (select row_number() over (order by qarar_minutes.attendee_rank(u.id,v_m.governance_unit_id,v_m.organization_id),u.full_name_ar)::integer n, u.full_name_ar,
              qarar_minutes.attendee_capacity(u.id,v_m.governance_unit_id,v_m.organization_id) role_name
            from qarar_attendance.attendance_records ar join qarar_iam.users u on u.id=ar.user_id
            where ar.meeting_id=v_m.id and ar.attendance_status in ('present','late','remote')) x),'| 1 | لا يوجد حضور موثق. | |'),
    case when exists(select 1 from qarar_attendance.attendance_records ar where ar.meeting_id=v_m.id and ar.attendance_status='excused')
      then E'وقد تغيّب بعذر كلٌّ من:\n\n| م | الاسم | الصفة |\n| --- | --- | --- |\n'||(
        select string_agg('| '||n||' | '||full_name_ar||' | '||role_name||' |',E'\n' order by n)
        from (select row_number() over (order by qarar_minutes.attendee_rank(u.id,v_m.governance_unit_id,v_m.organization_id),u.full_name_ar)::integer n, u.full_name_ar,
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

commit;
