-- Minutes follow the Al-Razi University layout: the attendance tables, the agenda by domain, then the
-- results and decisions domain by domain («الموضوع الأول: … الحيثيات … القرار (1) … جهة التنفيذ»).
-- The draft is written as markdown so the rich editor can open it, and the "decision text is in the
-- minutes" check compares the plain text, so formatting never makes a decision look missing.
begin;

-- The words of a minutes text without its markdown: escapes and emphasis marks removed, spaces collapsed.
create function qarar_minutes.plain_minutes_text(p_text text)
returns text language sql immutable security definer set search_path = pg_catalog as $$
  select btrim(regexp_replace(
    regexp_replace(regexp_replace(coalesce(p_text, ''), '\\(.)', '\1', 'g'), '(\*\*|__|<[^>]*>)', '', 'g'),
    '\s+', ' ', 'g'))
$$;
alter function qarar_minutes.plain_minutes_text(text) owner to qarar_minutes_executor;
revoke all on function qarar_minutes.plain_minutes_text(text) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION qarar_minutes.submit_meeting_minutes(p_meeting_id uuid, p_content_final text, p_expected_updated_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m qarar_meetings.meetings%rowtype; v_min qarar_minutes.meeting_minutes%rowtype; v_rule text; v_count int; v_stale text;
begin
  if char_length(btrim(coalesce(p_content_final,''))) < 20 then raise exception 'يجب ألا يقل النص النهائي للمحضر عن 20 حرفًا.' using errcode='22023'; end if;
  select * into v_m from qarar_meetings.meetings where id=p_meeting_id and organization_id=qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception 'الاجتماع غير موجود.' using errcode='P0002'; end if;
  if not qarar_attendance.can_operate_live_meeting(v_m.id) then raise exception 'يُعدّ المحضر رئيس المجلس أو مقرره أو مدير الاجتماع.' using errcode='42501', detail='minutes.operate denied'; end if;
  -- Same key as the decision text edit command: a decision text cannot change
  -- between the check below and the minutes leaving for approval.
  perform pg_advisory_xact_lock(hashtextextended('meeting-minutes-sync:' || v_m.id::text, 0));
  if v_m.status <> 'waiting_for_minutes' then raise exception 'الاجتماع ليس في مرحلة إعداد المحضر.' using errcode='23514'; end if;
  select * into v_min from qarar_minutes.meeting_minutes where meeting_id=v_m.id for update;
  if v_min.id is null then raise exception 'احفظ مسودة المحضر أولًا.' using errcode='23514'; end if;
  if p_expected_updated_at is null or p_expected_updated_at<>v_min.updated_at then raise exception 'تم تحديث المحضر؛ أعد تحميله.' using errcode='PT409'; end if;
  if v_m.quorum_continuation is not null and strpos(qarar_minutes.plain_minutes_text(p_content_final),'تنبيه: انعقد الاجتماع واتُخذت قراراته بنصاب غير مكتمل.')=0 then
    raise exception 'يجب أن يتضمن المحضر تنبيه انعقاد الاجتماع واتخاذ قراراته بنصاب غير مكتمل؛ أعد توليد المسودة.' using errcode='23514';
  end if;
  -- The attendees certify this text, so it must carry every decision as it stands now.
  select string_agg(d.decision_no, '، ' order by d.decision_no) into v_stale
  from qarar_decisions.decisions d
  where d.meeting_id=v_m.id and d.organization_id=v_m.organization_id
    and strpos(qarar_minutes.plain_minutes_text(p_content_final), qarar_minutes.plain_minutes_text(d.decision_text))=0;
  if v_stale is not null then
    raise exception 'نص القرار % في المحضر لا يطابق نصه الحالي؛ أعد توليد المسودة أو حدّث النص قبل الإرسال للمصادقة.', v_stale using errcode='23514';
  end if;

  update qarar_minutes.meeting_minutes set content_final=btrim(p_content_final),status='ready_for_approval',
    reviewed_by_user_id=auth.uid(),reviewed_at=clock_timestamp() where id=v_min.id returning * into v_min;

  select minute_approval_rule into v_rule from qarar_core.governance_units where id=v_m.governance_unit_id;
  if v_rule='all_present_members' then
    insert into qarar_minutes.minute_approvals(organization_id,minute_id,user_id,membership_id)
    select v_m.organization_id,v_min.id,a.user_id,a.membership_id from qarar_attendance.attendance_records a
    where a.meeting_id=v_m.id and a.attendance_status in('present','late','remote') and a.verification_status='verified'
    on conflict(minute_id,user_id) do nothing;
  else
    insert into qarar_minutes.minute_approvals(organization_id,minute_id,user_id,membership_id)
    select v_m.organization_id,v_min.id,ms.user_id,ms.id from qarar_iam.memberships ms join qarar_iam.roles r on r.id=ms.role_id
    where ms.governance_unit_id=v_m.governance_unit_id and ms.membership_status='active'
      and ms.start_date<=current_date and (ms.end_date is null or ms.end_date>=current_date)
      and r.code in('council_chair','council_rapporteur')
    on conflict(minute_id,user_id) do nothing;
  end if;
  select count(*) into v_count from qarar_minutes.minute_approvals where minute_id=v_min.id;
  if v_count=0 then raise exception 'لا يوجد مصادقون فعّالون للمحضر؛ تحقق من قيادة المجلس أو قاعدة المصادقة.' using errcode='23514'; end if;
  update qarar_meetings.meetings set status='waiting_for_approval' where id=v_m.id;
  insert into qarar_meetings.meeting_status_history(organization_id,meeting_id,from_status,to_status,changed_by_user_id,change_reason)
  values(v_m.organization_id,v_m.id,v_m.status,'waiting_for_approval',auth.uid(),'إحالة المحضر للمصادقة');
  perform qarar_audit.append_audit_log(v_m.organization_id,'minutes.submit','meeting_minutes',v_min.id,jsonb_build_object('approvers',v_count));
  return jsonb_build_object('id',v_min.id,'status','ready_for_approval','approvers',v_count);
end $function$;

-- The agenda as the minutes lay it out. The meetings module owns the domain reading.
create function qarar_meetings.minutes_agenda_outline(p_meeting_id uuid, p_organization_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$
  with rows as (
    select c.sort_order sec_sort, c.name_ar sec_name, 0 kind_rank, o.item_order ord, 'opening'::text kind, o.item_key item_key,
           null::uuid agenda_item_id, null::text title_ar, o.status status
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
           1, ai.agenda_order, 'topic', null, ai.id, t2.title_ar, ai.agenda_status
    from qarar_meetings.agenda_items ai join qarar_topics.topics t2 on t2.id = ai.topic_id
    where ai.meeting_id = p_meeting_id and ai.organization_id = p_organization_id
  ), numbered as (
    select r.*, row_number() over (order by sec_sort, kind_rank, ord)::integer item_no,
           dense_rank() over (order by sec_sort, sec_name)::integer sec_no
    from rows r
  )
  select coalesce(jsonb_agg(jsonb_build_object('section_no', sec_no, 'section_name', sec_name, 'item_no', item_no, 'kind', kind,
    'item_key', item_key, 'agenda_item_id', agenda_item_id, 'title_ar', title_ar, 'status', status) order by item_no), '[]'::jsonb)
  from numbered
$$;
alter function qarar_meetings.minutes_agenda_outline(uuid, uuid) owner to qarar_meetings_executor;
revoke all on function qarar_meetings.minutes_agenda_outline(uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function qarar_meetings.minutes_agenda_outline(uuid, uuid) to qarar_minutes_executor;
insert into qarar_architecture.module_function_execute_allowlist(source_module, target_schema, function_name, identity_arguments, rationale) values
  ('minutes', 'qarar_meetings', 'minutes_agenda_outline', 'p_meeting_id uuid, p_organization_id uuid', 'The minutes lay the agenda out by domain, as the meeting did.')
on conflict do nothing;

create function qarar_minutes.arabic_ordinal(p_n integer, p_feminine boolean)
returns text language sql immutable security definer set search_path = pg_catalog as $$
  select coalesce((case when p_feminine
    then array['أولاً','ثانياً','ثالثاً','رابعاً','خامساً','سادساً','سابعاً','ثامناً','تاسعاً','عاشراً']
    else array['الأول','الثاني','الثالث','الرابع','الخامس','السادس','السابع','الثامن','التاسع','العاشر','الحادي عشر','الثاني عشر','الثالث عشر','الرابع عشر','الخامس عشر','السادس عشر','السابع عشر','الثامن عشر','التاسع عشر','العشرون'] end)[p_n], p_n::text)
$$;
alter function qarar_minutes.arabic_ordinal(integer, boolean) owner to qarar_minutes_executor;
revoke all on function qarar_minutes.arabic_ordinal(integer, boolean) from public, anon, authenticated, service_role;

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
          case when v_row->>'status'='done' then 'الموافقة على جدول الأعمال.' else 'لم يُسجَّل إقرار جدول الأعمال أثناء الاجتماع.' end;
      elsif v_row->>'item_key'='previous_minutes_approval' then
        select m.meeting_no, m.scheduled_date into v_previous from qarar_meetings.meetings m
         where m.governance_unit_id=v_m.governance_unit_id and m.organization_id=v_m.organization_id and m.id<>v_m.id
           and m.status in ('closed','archived') and m.scheduled_date<=v_m.scheduled_date order by m.scheduled_date desc, m.created_at desc limit 1;
        v_text := case when v_previous.meeting_no is null then 'لا يوجد محضر سابق لهذا المجلس في النظام.' else 'محضر اجتماع المجلس رقم ('||v_previous.meeting_no||') بتاريخ '||v_previous.scheduled_date::text||'.' end;
        v_results := v_results||E'مناقشة وإقرار المحضر السابق.\n\n**الحيثيات:** استعرض المجلس '||v_text||E'\n\n**القرار ('||(v_row->>'item_no')||'):** '||
          case when v_previous.meeting_no is null then 'لا يوجد محضر سابق للإقرار.' when v_row->>'status'='done' then 'إقرار '||v_text else 'لم يُسجَّل إقرار المحضر السابق أثناء الاجتماع.' end;
      else
        v_results := v_results||E'متابعة تنفيذ القرارات السابقة.\n\n**الحيثيات:** تابع المجلس تنفيذ القرارات الصادرة في الاجتماعات السابقة.\n\n**القرار ('||(v_row->>'item_no')||'):** '||
          case when v_row->>'status'='done' then 'أُحيط المجلس علماً بمتابعة تنفيذ القرارات السابقة.' else 'لم تُسجَّل متابعة تنفيذ القرارات السابقة أثناء الاجتماع.' end;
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

insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), substr(p.pronamespace::regnamespace::text, 7), p.pronamespace::regnamespace::text, false
from pg_proc p where (p.pronamespace = 'qarar_minutes'::regnamespace and p.proname in ('plain_minutes_text', 'arabic_ordinal'))
   or (p.pronamespace = 'qarar_meetings'::regnamespace and p.proname = 'minutes_agenda_outline')
on conflict (function_name, identity_arguments) do update
set function_oid = excluded.function_oid, module_code = excluded.module_code, owning_schema = excluded.owning_schema;

insert into qarar_architecture.module_function_execute_allowlist(source_module, target_schema, function_name, identity_arguments, rationale)
values ('minutes', 'qarar_meetings', 'minutes_agenda_outline', 'p_meeting_id uuid, p_organization_id uuid', 'The generated minutes list the agenda by domain with its opening items')
on conflict do nothing;

commit;
