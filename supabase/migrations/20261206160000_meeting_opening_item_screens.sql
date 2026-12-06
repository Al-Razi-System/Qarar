-- Opening items stop being a stamp: an item is opened for discussion, shown to the council with what it approves
-- (the agenda, the previous minutes, the previous decisions' tasks), and confirmed with a recorded resolution text.
-- Impact map: docs/engineering/impact/MEETING_OPENING_SCREENS_20261206_AR.md
begin;

alter table qarar_meetings.meeting_opening_items
  add column opened_at timestamptz,
  add column opened_by_user_id uuid,
  add column resolution_text text,
  add column resolution_edited boolean not null default false,
  add column previous_meeting_id uuid;
alter table qarar_meetings.meeting_opening_items drop constraint meeting_opening_items_status_check;
alter table qarar_meetings.meeting_opening_items
  add constraint meeting_opening_items_status_check check (status in ('pending', 'in_discussion', 'done')),
  add constraint meeting_opening_items_open_has_time check (status <> 'in_discussion' or opened_at is not null),
  add constraint meeting_opening_items_resolution_length check (resolution_text is null or char_length(resolution_text) between 5 and 1000);

-- The previous minutes of the council, uploaded when the system holds none. One file per meeting.
create table qarar_meetings.meeting_opening_documents (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  meeting_id uuid not null unique,
  file_name text not null check (char_length(file_name) between 1 and 255),
  storage_path text not null,
  mime_type text not null,
  file_size_bytes bigint not null check (file_size_bytes > 0),
  uploaded_by_user_id uuid not null,
  created_at timestamptz not null default now(),
  foreign key (meeting_id, organization_id) references qarar_meetings.meetings(id, organization_id) on delete cascade
);
alter table qarar_meetings.meeting_opening_documents enable row level security;
alter table qarar_meetings.meeting_opening_documents force row level security;
revoke all on qarar_meetings.meeting_opening_documents from public, anon, authenticated, service_role;
grant select, insert, update, delete on qarar_meetings.meeting_opening_documents to qarar_meetings_executor;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('meeting_opening_documents', 'meetings', false) on conflict do nothing;

-- Verifying an uploaded file needs the object store, as the execution module does for evidence.
grant usage on schema storage to qarar_meetings_executor;
grant select on storage.objects to qarar_meetings_executor;
insert into qarar_architecture.module_table_read_allowlist(source_module, target_schema, table_name, rationale) values
  ('meetings', 'storage', 'objects', 'The previous minutes file is checked in the private store before it is recorded.')
on conflict do nothing;

-- Who runs the opening: the council's chair or rapporteur, in the meeting's own context.
create function qarar_meetings.can_run_opening(p_governance_unit_id uuid)
returns boolean language sql stable security definer set search_path = pg_catalog as $$
  select qarar_iam.has_unit_role_code(p_governance_unit_id, array['council_chair', 'council_rapporteur'])
$$;

-- The council's last finished meeting before this one: where the previous minutes and decisions come from.
create function qarar_meetings.opening_previous_meeting_id(p_meeting_id uuid)
returns uuid language sql stable security definer set search_path = pg_catalog as $$
  select p.id from qarar_meetings.meetings m
  join qarar_meetings.meetings p on p.governance_unit_id = m.governance_unit_id and p.organization_id = m.organization_id
    and p.id <> m.id and p.status in ('closed', 'archived') and p.scheduled_date <= m.scheduled_date
  where m.id = p_meeting_id
  order by p.scheduled_date desc, p.created_at desc limit 1
$$;

create function qarar_meetings.opening_default_resolution(p_meeting_id uuid, p_item_key text)
returns text language plpgsql stable security definer set search_path = pg_catalog as $$
declare v_prev qarar_meetings.meetings%rowtype; v_doc boolean;
begin
  select p.* into v_prev from qarar_meetings.meetings p where p.id = qarar_meetings.opening_previous_meeting_id(p_meeting_id);
  select exists(select 1 from qarar_meetings.meeting_opening_documents where meeting_id = p_meeting_id) into v_doc;
  return case p_item_key
    when 'agenda_approval' then 'أقرّ المجلس جدول أعمال الاجتماع بصيغته المعروضة.'
    when 'previous_minutes_approval' then
      case when v_prev.id is not null then 'أقرّ المجلس محضر الاجتماع السابق رقم (' || v_prev.meeting_no || ') المنعقد بتاريخ ' || v_prev.scheduled_date::text || '.'
           when v_doc then 'أقرّ المجلس محضر الاجتماع السابق المرفوع في النظام.'
           else 'لا يوجد محضر سابق لهذا المجلس في النظام، فلا محضر للإقرار.' end
    else
      case when v_prev.id is not null then 'تابع المجلس تنفيذ القرارات السابقة وأُحيط علماً بمستوى تنفيذها.'
           else 'لا توجد قرارات سابقة لهذا المجلس في النظام للمتابعة.' end
  end;
end $$;

-- What an item shows the council. Callers have already proved access to the meeting.
create function qarar_meetings.opening_item_view(p_meeting_id uuid, p_item_key text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare
  v_m qarar_meetings.meetings%rowtype; v_item qarar_meetings.meeting_opening_items%rowtype;
  v_prev uuid; v_prev_json jsonb; v_minutes jsonb; v_doc jsonb; v_decisions jsonb; v_summary jsonb; v_out jsonb;
begin
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  select * into v_item from qarar_meetings.meeting_opening_items where meeting_id = v_m.id and item_key = p_item_key;
  if v_item.id is null then raise exception using errcode = 'P0002', message = 'بند الافتتاح غير موجود.'; end if;
  v_prev := qarar_meetings.opening_previous_meeting_id(v_m.id);
  v_out := jsonb_build_object(
    'item', jsonb_build_object('key', v_item.item_key, 'order', v_item.item_order, 'status', v_item.status,
      'opened_at', v_item.opened_at, 'completed_at', v_item.completed_at,
      'resolution_text', v_item.resolution_text, 'resolution_edited', v_item.resolution_edited,
      'completed_by_name_ar', (select u.full_name_ar from qarar_iam.users u where u.id = v_item.completed_by_user_id)),
    'default_resolution_text', qarar_meetings.opening_default_resolution(v_m.id, p_item_key),
    'can_run', v_m.status = 'in_progress' and qarar_meetings.can_run_opening(v_m.governance_unit_id));

  if p_item_key = 'agenda_approval' then
    return v_out || jsonb_build_object('agenda', coalesce((
      select jsonb_agg(jsonb_build_object('agenda_item_id', ai.id, 'agenda_order', ai.agenda_order, 'title_ar', t.title_ar, 'topic_no', t.topic_no,
        'domain_id', coalesce(c.id, e.id), 'domain_name_ar', coalesce(c.name_ar, e.name_ar)) order by ai.agenda_order)
      from qarar_meetings.agenda_items ai
      join qarar_topics.topics t on t.id = ai.topic_id
      left join qarar_governance.topic_type_versions_v2 v on v.id = t.topic_type_version_id
      left join qarar_governance.topic_classifications_v2 c on c.id = v.classification_id
      left join qarar_governance.topic_classifications_v2 e on e.organization_id = ai.organization_id and e.system_key = 'emerging'
      where ai.meeting_id = v_m.id), '[]'::jsonb));
  end if;

  select jsonb_build_object('meeting_id', pm.id, 'meeting_no', pm.meeting_no, 'title_ar', pm.title_ar, 'scheduled_date', pm.scheduled_date)
    into v_prev_json from qarar_meetings.meetings pm where pm.id = v_prev;
  select jsonb_build_object('text', mm.content_final, 'approved_at', mm.approved_at) into v_minutes
    from qarar_minutes.meeting_minutes mm where mm.meeting_id = v_prev and mm.organization_id = v_m.organization_id
     and mm.status = 'approved' and mm.content_final is not null;
  select jsonb_build_object('id', d.id, 'file_name', d.file_name, 'mime_type', d.mime_type, 'file_size_bytes', d.file_size_bytes, 'created_at', d.created_at)
    into v_doc from qarar_meetings.meeting_opening_documents d where d.meeting_id = v_m.id;
  v_out := v_out || jsonb_build_object('previous_meeting', v_prev_json, 'minutes', v_minutes, 'document', v_doc);

  if p_item_key = 'previous_minutes_approval' then
    return v_out || jsonb_build_object('can_upload', v_m.status = 'in_progress' and v_item.status <> 'done'
      and qarar_meetings.can_run_opening(v_m.governance_unit_id) and v_minutes is null);
  end if;

  -- Previous decisions that were given tasks, each with the level its tasks have reached.
  select coalesce(jsonb_agg(jsonb_build_object('decision_id', d.id, 'decision_no', d.decision_no, 'decision_text', d.decision_text,
      'agenda_title_ar', t.title_ar, 'tasks', x.tasks) order by d.issued_at, d.decision_no), '[]'::jsonb)
    into v_decisions
  from qarar_decisions.decisions d
  join qarar_topics.topics t on t.id = d.topic_id
  cross join lateral (
    select jsonb_agg(jsonb_build_object('id', a.id, 'action_no', a.action_no, 'title_ar', a.title_ar, 'status', a.status,
        'progress_percent', a.progress_percent, 'due_date', a.due_date,
        'overdue', a.status not in ('completed', 'closed') and a.due_date is not null and a.due_date < current_date,
        'assignee_ar', coalesce(u.full_name_ar, gu.name_ar)) order by a.created_at, a.action_no) as tasks
    from qarar_execution.action_items a
    left join qarar_iam.users u on u.id = a.assigned_user_id
    left join qarar_core.governance_units gu on gu.id = a.assigned_unit_id
    where a.decision_id = d.id and a.organization_id = d.organization_id and a.status <> 'cancelled') x
  where d.meeting_id = v_prev and d.organization_id = v_m.organization_id
    and d.decision_status not in ('draft', 'rejected', 'cancelled') and x.tasks is not null;
  select jsonb_build_object(
      'total', count(*),
      'completed', count(*) filter (where task->>'status' in ('completed', 'closed')),
      'overdue', count(*) filter (where (task->>'overdue')::boolean),
      'not_started', count(*) filter (where task->>'status' = 'new'),
      'average_progress', coalesce(round(avg((task->>'progress_percent')::numeric))::int, 0))
    into v_summary
  from jsonb_array_elements(v_decisions) dec, jsonb_array_elements(dec->'tasks') task;
  return v_out || jsonb_build_object('decisions', v_decisions, 'summary', v_summary,
    'fallback_minutes', case when jsonb_array_length(v_decisions) = 0 then v_minutes else null end);
end $$;

create function qarar_meetings.get_meeting_opening_item(p_meeting_id uuid, p_item_key text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  perform qarar_meetings.get_meeting_detail(p_meeting_id);
  return qarar_meetings.opening_item_view(p_meeting_id, p_item_key);
end $$;

-- The structure's flag now says what the actions allow: chair or rapporteur while the meeting runs. It used to include
-- system admins whom the action refused, an enabled action the server rejected.
create or replace function qarar_meetings.meeting_agenda_structure(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare v_m qarar_meetings.meetings%rowtype;
begin
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  return jsonb_build_object(
    'domains', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name_ar', c.name_ar, 'sort_order', c.sort_order, 'system_key', c.system_key) order by c.sort_order)
      from qarar_governance.topic_classifications_v2 c where c.organization_id = v_m.organization_id and c.status <> 'retired'
       or c.id in (select v.classification_id from qarar_meetings.agenda_items ai join qarar_topics.topics t on t.id = ai.topic_id
                   join qarar_governance.topic_type_versions_v2 v on v.id = t.topic_type_version_id where ai.meeting_id = v_m.id)), '[]'::jsonb),
    'items', coalesce((select jsonb_agg(jsonb_build_object('agenda_item_id', ai.id,
        'domain_id', (select c.id from qarar_topics.topics t join qarar_governance.topic_type_versions_v2 v on v.id = t.topic_type_version_id
                        join qarar_governance.topic_classifications_v2 c on c.id = v.classification_id where t.id = ai.topic_id),
        'domain_sort', qarar_meetings.topic_domain_sort(ai.organization_id, ai.topic_id)) order by ai.agenda_order)
      from qarar_meetings.agenda_items ai where ai.meeting_id = v_m.id), '[]'::jsonb),
    'opening_items', coalesce((select jsonb_agg(jsonb_build_object('key', o.item_key, 'order', o.item_order, 'status', o.status,
        'completed_at', o.completed_at, 'completed_by_name_ar', u.full_name_ar,
        'resolution_text', o.resolution_text, 'resolution_edited', o.resolution_edited, 'opened_at', o.opened_at,
        'title_ar', case o.item_key when 'agenda_approval' then 'قراءة وإقرار جدول الأعمال'
          when 'previous_minutes_approval' then 'قراءة وإقرار محضر الاجتماع السابق' else 'متابعة تنفيذ القرارات السابقة' end) order by o.item_order)
      from qarar_meetings.meeting_opening_items o left join qarar_iam.users u on u.id = o.completed_by_user_id
      where o.meeting_id = v_m.id), '[]'::jsonb),
    'can_complete_opening', v_m.status = 'in_progress' and qarar_meetings.can_run_opening(v_m.governance_unit_id)
  );
end $$;

-- Opens the discussion of one item. One item at a time; the meeting's row lock serialises two screens.
create function qarar_meetings.open_meeting_opening_item(p_meeting_id uuid, p_item_key text)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare v_m qarar_meetings.meetings%rowtype; v_item qarar_meetings.meeting_opening_items%rowtype; actor uuid := auth.uid();
begin
  if actor is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if not qarar_meetings.can_run_opening(v_m.governance_unit_id) then
    raise exception using errcode = '42501', message = 'فتح بنود الافتتاح من اختصاص رئيس المجلس ومقرره.';
  end if;
  if v_m.status <> 'in_progress' then
    raise exception using errcode = '23514', message = 'تُفتح بنود الافتتاح أثناء انعقاد الاجتماع فقط.';
  end if;
  select * into v_item from qarar_meetings.meeting_opening_items where meeting_id = v_m.id and item_key = p_item_key for update;
  if v_item.id is null then raise exception using errcode = 'P0002', message = 'بند الافتتاح غير موجود.'; end if;
  if v_item.status = 'done' then raise exception using errcode = '23514', message = 'أُقرّ هذا البند من قبل.'; end if;
  if v_item.status = 'pending' then
    if exists(select 1 from qarar_meetings.meeting_opening_items where meeting_id = v_m.id and status = 'in_discussion') then
      raise exception using errcode = 'PT409', message = 'يوجد بند افتتاح آخر قيد المناقشة؛ أقرّه أولاً.';
    end if;
    update qarar_meetings.meeting_opening_items set status = 'in_discussion', opened_at = clock_timestamp(), opened_by_user_id = actor where id = v_item.id;
    perform qarar_audit.append_audit_log(v_m.organization_id, 'meetings.opening_item.open', 'meetings', v_m.id, jsonb_build_object('item_key', p_item_key));
  end if;
  return qarar_meetings.meeting_agenda_structure(v_m.id);
end $$;

-- Confirms an item that is in discussion with the resolution text the chair settled on (the default or an edit of it).
create function qarar_meetings.confirm_meeting_opening_item(p_meeting_id uuid, p_item_key text, p_resolution_text text)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_m qarar_meetings.meetings%rowtype; v_item qarar_meetings.meeting_opening_items%rowtype; actor uuid := auth.uid();
  v_text text := nullif(btrim(coalesce(p_resolution_text, '')), ''); v_default text;
begin
  if actor is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if not qarar_meetings.can_run_opening(v_m.governance_unit_id) then
    raise exception using errcode = '42501', message = 'إقرار بنود الافتتاح من اختصاص رئيس المجلس ومقرره.';
  end if;
  if v_m.status <> 'in_progress' then
    raise exception using errcode = '23514', message = 'تُقرّ بنود الافتتاح أثناء انعقاد الاجتماع فقط.';
  end if;
  select * into v_item from qarar_meetings.meeting_opening_items where meeting_id = v_m.id and item_key = p_item_key for update;
  if v_item.id is null then raise exception using errcode = 'P0002', message = 'بند الافتتاح غير موجود.'; end if;
  if v_item.status = 'done' then return qarar_meetings.meeting_agenda_structure(v_m.id); end if;
  if v_item.status <> 'in_discussion' then
    raise exception using errcode = '23514', message = 'افتح مناقشة البند قبل إقراره.';
  end if;
  if v_text is null or char_length(v_text) not between 5 and 1000 then
    raise exception using errcode = '23514', message = 'اكتب صيغة الإقرار (من 5 إلى 1000 حرف).';
  end if;
  v_default := qarar_meetings.opening_default_resolution(v_m.id, p_item_key);
  update qarar_meetings.meeting_opening_items set
    status = 'done', completed_at = clock_timestamp(), completed_by_user_id = actor,
    resolution_text = v_text,
    resolution_edited = regexp_replace(v_text, '\s+', ' ', 'g') <> regexp_replace(btrim(v_default), '\s+', ' ', 'g'),
    previous_meeting_id = case when p_item_key = 'agenda_approval' then null else qarar_meetings.opening_previous_meeting_id(v_m.id) end
  where id = v_item.id;
  perform qarar_audit.append_audit_log(v_m.organization_id, 'meetings.opening_item.confirm', 'meetings', v_m.id,
    jsonb_build_object('item_key', p_item_key, 'resolution_edited', regexp_replace(v_text, '\s+', ' ', 'g') <> regexp_replace(btrim(v_default), '\s+', ' ', 'g')));
  return qarar_meetings.meeting_agenda_structure(v_m.id);
end $$;

-- The old direct approval recorded an item nobody had been shown. It now sends the caller to the opening flow.
create or replace function qarar_meetings.complete_meeting_opening_item(p_meeting_id uuid, p_item_key text)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare v_m qarar_meetings.meetings%rowtype;
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if not qarar_meetings.can_run_opening(v_m.governance_unit_id) then
    raise exception using errcode = '42501', message = 'إقرار بنود الافتتاح من اختصاص رئيس المجلس ومقرره.';
  end if;
  raise exception using errcode = '23514', message = 'يُقرّ بند الافتتاح بعد فتح مناقشته وعرض ما يُقرّ عليه.';
end $$;

-- Records the previous minutes uploaded to the private store. Only while the item is not confirmed and the system holds no approved minutes.
create function qarar_meetings.register_previous_minutes_document(p_meeting_id uuid, p_file_name text, p_storage_path text, p_mime_type text, p_file_size_bytes bigint)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_m qarar_meetings.meetings%rowtype; v_item qarar_meetings.meeting_opening_items%rowtype; actor uuid := auth.uid();
  v_prev uuid; v_old text; v_object record; v_row qarar_meetings.meeting_opening_documents%rowtype;
begin
  if actor is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if not qarar_meetings.can_run_opening(v_m.governance_unit_id) then
    raise exception using errcode = '42501', message = 'رفع المحضر السابق من اختصاص رئيس المجلس ومقرره.';
  end if;
  if v_m.status <> 'in_progress' then
    raise exception using errcode = '23514', message = 'يُرفع المحضر السابق أثناء انعقاد الاجتماع فقط.';
  end if;
  select * into v_item from qarar_meetings.meeting_opening_items where meeting_id = v_m.id and item_key = 'previous_minutes_approval' for update;
  if v_item.id is null or v_item.status = 'done' then
    raise exception using errcode = '23514', message = 'أُقرّ بند المحضر السابق، فلا يُستبدل ملفه.';
  end if;
  v_prev := qarar_meetings.opening_previous_meeting_id(v_m.id);
  if exists(select 1 from qarar_minutes.meeting_minutes mm where mm.meeting_id = v_prev and mm.status = 'approved' and mm.content_final is not null) then
    raise exception using errcode = '23514', message = 'محضر الاجتماع السابق معتمد في النظام، فلا حاجة لرفع ملف.';
  end if;
  if p_storage_path is null or p_storage_path not like 'previous-minutes/' || v_m.id::text || '/%' or p_storage_path like '%..%' then
    raise exception using errcode = '22023', message = 'مسار الملف لا يتبع هذا الاجتماع.';
  end if;
  if p_file_name is null or char_length(btrim(p_file_name)) not between 1 and 255 or p_file_size_bytes is null or p_file_size_bytes <= 0 then
    raise exception using errcode = '22023', message = 'اسم الملف أو حجمه غير صالح.';
  end if;
  select name, metadata into v_object from storage.objects where bucket_id = 'qarar-evidence' and name = p_storage_path;
  if v_object.name is null or coalesce((v_object.metadata->>'size')::bigint, -1) <> p_file_size_bytes
     or coalesce(v_object.metadata->>'mimetype', '') <> p_mime_type then
    raise exception using errcode = '23514', message = 'لم يُعثر على الملف في المخزن، أو لا يطابق بياناته؛ أعد رفعه.';
  end if;
  select storage_path into v_old from qarar_meetings.meeting_opening_documents where meeting_id = v_m.id;
  delete from qarar_meetings.meeting_opening_documents where meeting_id = v_m.id;
  insert into qarar_meetings.meeting_opening_documents(organization_id, meeting_id, file_name, storage_path, mime_type, file_size_bytes, uploaded_by_user_id)
  values (v_m.organization_id, v_m.id, btrim(p_file_name), p_storage_path, p_mime_type, p_file_size_bytes, actor) returning * into v_row;
  perform qarar_audit.append_audit_log(v_m.organization_id, 'meetings.opening_item.document_upload', 'meetings', v_m.id,
    jsonb_build_object('file_name', v_row.file_name, 'replaced', v_old is not null));
  return jsonb_build_object('id', v_row.id, 'file_name', v_row.file_name, 'storage_path', v_row.storage_path, 'mime_type', v_row.mime_type,
    'file_size_bytes', v_row.file_size_bytes, 'replaced_storage_path', v_old);
end $$;

-- The path of the uploaded file, for the download route; gated like the read.
create function qarar_meetings.get_previous_minutes_document(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare v_row qarar_meetings.meeting_opening_documents%rowtype;
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  perform qarar_meetings.get_meeting_detail(p_meeting_id);
  select * into v_row from qarar_meetings.meeting_opening_documents where meeting_id = p_meeting_id and organization_id = qarar_iam.current_organization_id();
  if v_row.id is null then raise exception using errcode = 'P0002', message = 'لم يُرفع محضر لهذا الاجتماع.'; end if;
  return jsonb_build_object('id', v_row.id, 'file_name', v_row.file_name, 'storage_path', v_row.storage_path, 'mime_type', v_row.mime_type);
end $$;

-- Ownership, privileges and registries.
alter function qarar_meetings.can_run_opening(uuid) owner to qarar_meetings_executor;
alter function qarar_meetings.opening_previous_meeting_id(uuid) owner to qarar_meetings_executor;
alter function qarar_meetings.opening_default_resolution(uuid, text) owner to qarar_meetings_executor;
alter function qarar_meetings.opening_item_view(uuid, text) owner to qarar_meetings_executor;
alter function qarar_meetings.get_meeting_opening_item(uuid, text) owner to qarar_meetings_executor;
alter function qarar_meetings.open_meeting_opening_item(uuid, text) owner to qarar_meetings_executor;
alter function qarar_meetings.confirm_meeting_opening_item(uuid, text, text) owner to qarar_meetings_executor;
alter function qarar_meetings.register_previous_minutes_document(uuid, text, text, text, bigint) owner to qarar_meetings_executor;
alter function qarar_meetings.get_previous_minutes_document(uuid) owner to qarar_meetings_executor;
revoke all on function
  qarar_meetings.can_run_opening(uuid), qarar_meetings.opening_previous_meeting_id(uuid), qarar_meetings.opening_default_resolution(uuid, text),
  qarar_meetings.opening_item_view(uuid, text), qarar_meetings.get_meeting_opening_item(uuid, text),
  qarar_meetings.open_meeting_opening_item(uuid, text), qarar_meetings.confirm_meeting_opening_item(uuid, text, text),
  qarar_meetings.register_previous_minutes_document(uuid, text, text, text, bigint), qarar_meetings.get_previous_minutes_document(uuid)
  from public, anon, authenticated, service_role;
grant execute on function
  qarar_meetings.get_meeting_opening_item(uuid, text), qarar_meetings.open_meeting_opening_item(uuid, text),
  qarar_meetings.confirm_meeting_opening_item(uuid, text, text),
  qarar_meetings.register_previous_minutes_document(uuid, text, text, text, bigint), qarar_meetings.get_previous_minutes_document(uuid)
  to qarar_api_executor;

create function api_v2.get_meeting_opening_item_v2(p_meeting_id uuid, p_item_key text)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$ select qarar_meetings.get_meeting_opening_item($1, $2) $$;
create function api_v2.open_meeting_opening_item_v2(p_meeting_id uuid, p_item_key text)
returns jsonb language sql security definer set search_path = pg_catalog as $$ select qarar_meetings.open_meeting_opening_item($1, $2) $$;
create function api_v2.confirm_meeting_opening_item_v2(p_meeting_id uuid, p_item_key text, p_resolution_text text)
returns jsonb language sql security definer set search_path = pg_catalog as $$ select qarar_meetings.confirm_meeting_opening_item($1, $2, $3) $$;
create function api_v2.register_previous_minutes_document_v2(p_meeting_id uuid, p_file_name text, p_storage_path text, p_mime_type text, p_file_size_bytes bigint)
returns jsonb language sql security definer set search_path = pg_catalog as $$ select qarar_meetings.register_previous_minutes_document($1, $2, $3, $4, $5) $$;
create function api_v2.get_previous_minutes_document_v2(p_meeting_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$ select qarar_meetings.get_previous_minutes_document($1) $$;
alter function api_v2.get_meeting_opening_item_v2(uuid, text) owner to qarar_api_executor;
alter function api_v2.open_meeting_opening_item_v2(uuid, text) owner to qarar_api_executor;
alter function api_v2.confirm_meeting_opening_item_v2(uuid, text, text) owner to qarar_api_executor;
alter function api_v2.register_previous_minutes_document_v2(uuid, text, text, text, bigint) owner to qarar_api_executor;
alter function api_v2.get_previous_minutes_document_v2(uuid) owner to qarar_api_executor;
revoke all on function
  api_v2.get_meeting_opening_item_v2(uuid, text), api_v2.open_meeting_opening_item_v2(uuid, text), api_v2.confirm_meeting_opening_item_v2(uuid, text, text),
  api_v2.register_previous_minutes_document_v2(uuid, text, text, text, bigint), api_v2.get_previous_minutes_document_v2(uuid)
  from public, anon, service_role;
grant execute on function
  api_v2.get_meeting_opening_item_v2(uuid, text), api_v2.open_meeting_opening_item_v2(uuid, text), api_v2.confirm_meeting_opening_item_v2(uuid, text, text),
  api_v2.register_previous_minutes_document_v2(uuid, text, text, text, bigint), api_v2.get_previous_minutes_document_v2(uuid)
  to authenticated;

insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'meetings', 'qarar_meetings', false
from pg_proc p where p.pronamespace = 'qarar_meetings'::regnamespace
  and p.proname in ('can_run_opening', 'opening_previous_meeting_id', 'opening_default_resolution', 'opening_item_view', 'get_meeting_opening_item',
                    'open_meeting_opening_item', 'confirm_meeting_opening_item', 'register_previous_minutes_document', 'get_previous_minutes_document')
on conflict (function_name, identity_arguments) do update
set function_oid = excluded.function_oid, module_code = excluded.module_code, owning_schema = excluded.owning_schema;

insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
select 'v2', p.proname, 'qarar_meetings', regexp_replace(p.proname::text, '_v2$', ''), pg_get_function_identity_arguments(p.oid), 'meetings', 'authenticated'
from pg_proc p where p.pronamespace = 'api_v2'::regnamespace
  and p.proname in ('get_meeting_opening_item_v2', 'open_meeting_opening_item_v2', 'confirm_meeting_opening_item_v2',
                    'register_previous_minutes_document_v2', 'get_previous_minutes_document_v2');

notify pgrst, 'reload schema';
commit;
