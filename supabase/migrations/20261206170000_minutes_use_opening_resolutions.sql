-- The minutes draft writes the resolution the chair confirmed for each opening item (stored since 20261206160000)
-- instead of a stock sentence. An item confirmed before resolutions were stored keeps the previous wording.
-- Impact map: docs/engineering/impact/MEETING_OPENING_SCREENS_20261206_AR.md (follow-up, minutes consumer)
begin;

create or replace function qarar_meetings.minutes_agenda_outline(p_meeting_id uuid, p_organization_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$
  with rows as (
    select c.sort_order sec_sort, c.name_ar sec_name, 0 kind_rank, o.item_order ord, 'opening'::text kind, o.item_key item_key,
           null::uuid agenda_item_id, null::text title_ar, o.status status, o.resolution_text resolution_text
    from qarar_meetings.meeting_opening_items o
    join qarar_governance.topic_classifications_v2 c on c.organization_id = o.organization_id and c.system_key = 'opening'
    where o.meeting_id = p_meeting_id and o.organization_id = p_organization_id
    union all
    select qarar_meetings.topic_domain_sort(ai.organization_id, ai.topic_id),
           coalesce((select c.name_ar from qarar_topics.topics t
                       join qarar_governance.topic_type_versions_v2 v on v.id = t.topic_type_version_id and v.organization_id = t.organization_id
                       join qarar_governance.topic_classifications_v2 c on c.id = v.classification_id and c.organization_id = v.organization_id
                      where t.id = ai.topic_id),
                    (select e.name_ar from qarar_governance.topic_classifications_v2 e where e.organization_id = ai.organization_id and e.system_key = 'emerging'),
                    'مواضيع أخرى'),
           1, ai.agenda_order, 'topic', null, ai.id, t2.title_ar, ai.agenda_status, null::text
    from qarar_meetings.agenda_items ai join qarar_topics.topics t2 on t2.id = ai.topic_id
    where ai.meeting_id = p_meeting_id and ai.organization_id = p_organization_id
  ), numbered as (
    select r.*, row_number() over (order by sec_sort, kind_rank, ord)::integer item_no,
           dense_rank() over (order by sec_sort, sec_name)::integer sec_no
    from rows r
  )
  select coalesce(jsonb_agg(jsonb_build_object('section_no', sec_no, 'section_name', sec_name, 'item_no', item_no, 'kind', kind,
    'item_key', item_key, 'agenda_item_id', agenda_item_id, 'title_ar', title_ar, 'status', status, 'resolution_text', resolution_text) order by item_no), '[]'::jsonb)
  from numbered
$$;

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
  v_assignments:=qarar_meetings.minutes_assignment_lines(v_m.id,v_m.organization_id);
  v_outline:=qarar_meetings.minutes_agenda_outline(v_m.id,v_m.organization_id);

  v_content:=concat_ws(E'\n\n',
    '# محضر '||v_m.title_ar,
    case when v_m.quorum_continuation is not null then 'تنبيه: انعقد الاجتماع واتُخذت قراراته بنصاب غير مكتمل. السبب: '||(v_m.quorum_continuation->>'reason') end,
    case v_opening.timing_status
      when 'early' then 'تنبيه: بدأت الجلسة مبكرًا بتأكيد '||v_confirmation_label||'، قبل الموعد بـ '||v_opening.difference_minutes||' دقيقة.'
      when 'late' then 'تنبيه: بدأت الجلسة متأخرًا بتأكيد '||v_confirmation_label||'، بعد نهاية الموعد بـ '||v_opening.difference_minutes||' دقيقة.'
    end,
    '- **رقم الاجتماع:** '||v_m.meeting_no||E'\n- **التاريخ:** '||v_m.scheduled_date::text||E'\n- **الوقت:** '||v_m.start_time::text||' - '||v_m.end_time::text||E'\n- **المكان:** '||coalesce(v_m.location_details,v_m.location_type),
    'عقد '||coalesce(v_unit,'المجلس')||' جلسته '||v_m.title_ar||' بتاريخ '||v_m.scheduled_date::text||' في تمام الساعة '||substr(v_m.start_time::text,1,5)||' بحضور الأعضاء التالية أسماؤهم:',
    E'| م | الاسم | الصفة |\n| --- | --- | --- |\n'||coalesce((
      select string_agg('| '||n||' | '||full_name_ar||' | '||role_name||' |',E'\n' order by n)
      from (select row_number() over (order by u.full_name_ar)::integer n, u.full_name_ar,
              coalesce((select r.name_ar from qarar_iam.memberships ms join qarar_iam.roles r on r.id=ms.role_id where ms.id=ar.membership_id),'عضو') role_name
            from qarar_attendance.attendance_records ar join qarar_iam.users u on u.id=ar.user_id
            where ar.meeting_id=v_m.id and ar.attendance_status in ('present','late','remote')) x),'| 1 | لا يوجد حضور موثق. | |'),
    case when exists(select 1 from qarar_attendance.attendance_records ar where ar.meeting_id=v_m.id and ar.attendance_status='excused')
      then E'وقد تغيّب بعذر كلٌّ من:\n\n| م | الاسم | الصفة |\n| --- | --- | --- |\n'||(
        select string_agg('| '||n||' | '||full_name_ar||' | '||role_name||' |',E'\n' order by n)
        from (select row_number() over (order by u.full_name_ar)::integer n, u.full_name_ar,
                coalesce((select r.name_ar from qarar_iam.memberships ms join qarar_iam.roles r on r.id=ms.role_id where ms.id=ar.membership_id),'عضو') role_name
              from qarar_attendance.attendance_records ar join qarar_iam.users u on u.id=ar.user_id
              where ar.meeting_id=v_m.id and ar.attendance_status='excused') y) end,
    'وقد استهل رئيس المجلس الاجتماع بسم الله الرحمن الرحيم ورحّب بالأعضاء الحاضرين، ثم استعرض جدول الأعمال كما يلي:');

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
        case when v_decision.id is not null then E'\n\n**القرار ('||(v_row->>'item_no')||'):** '||v_decision.decision_text||E'\n\n*رقم القرار في النظام: '||v_decision.decision_no||'*'
             when v_row->>'status'='postponed' then E'\n\n**القرار ('||(v_row->>'item_no')||'):** أُجّل الموضوع.' else '' end;
      select string_agg(E'- تكليف: '||(line->>'title_ar')||'. المكلَّف: '||coalesce(line->>'assignee_ar','غير محدد')||
        '. المتابع: '||coalesce(line->>'follow_up_ar','غير محدد')||case when line->>'due_date' is null then '. بلا موعد إنجاز محدد'
        else '. المدة: '||(line->>'duration_days')||' يوماً، حتى '||(line->>'due_date') end||
        case when (line->>'requires_evidence')::boolean then '. يتطلب أدلة إنجاز' else '' end||coalesce(' ('||(line->>'action_no')||')','')||'.',E'\n' order by ord),
        string_agg(distinct coalesce(line->>'assignee_ar','غير محدد'),'، ')
      into v_text, v_executors
      from jsonb_array_elements(v_assignments) with ordinality as lines(line,ord) where line->>'agenda_item_id'=v_row->>'agenda_item_id';
      if v_text is not null then v_results := v_results||E'\n\n'||v_text||E'\n\n**جهة التنفيذ:** '||v_executors; end if;
    end if;
  end loop;
  v_content := E'qarar:markdown:v1\n'||v_content||v_results;
  v_result:=qarar_minutes.save_meeting_minutes_draft(v_m.id,v_content,null);
  update qarar_minutes.meeting_minutes set status='generated',generated_by_ai=false,generated_at=clock_timestamp()
  where id=(v_result->>'id')::uuid;
  return v_result||jsonb_build_object('status','generated','content_draft',v_content);
end $function$;

commit;
