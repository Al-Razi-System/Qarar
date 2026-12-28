-- One vote per topic, then several numbered decisions under it, each with its own assignments.
-- Owner decision, 28 December 2026. Impact map: docs/engineering/impact/SEVERAL_DECISIONS_PER_TOPIC_20261228_AR.md
--  * The first decision is drafted as before; every decision recorded so far is the first of its item.
--  * The council chair and the rapporteur add, reorder and remove further ones while the session runs. A decision is
--    removed only while the item keeps another and nothing was assigned on it; its number is never given again.
--  * An assignment is made on a chosen decision.
--  * The topic's route moves once, from the vote; nothing here touches it.
begin;

-- Edits one function in place and refuses to continue when its text is not the one this migration was written for.
create function pg_temp.edit_function(p_function regprocedure, p_old text, p_new text, p_times integer default 1)
returns void language plpgsql as $$
declare v_def text := pg_get_functiondef(p_function); v_found integer;
begin
  v_found := (length(v_def) - length(replace(v_def, p_old, ''))) / length(p_old);
  if v_found <> p_times then
    raise exception 'edit of % expected % occurrence(s) of [%], found %', p_function, p_times, p_old, v_found;
  end if;
  execute replace(v_def, p_old, p_new);
end $$;

-- 1. Several decisions on one agenda item ---------------------------------------------------------------------------

alter table qarar_decisions.decisions
  add column item_order integer not null default 1,
  add column client_request_id uuid;
alter table qarar_decisions.decisions
  add constraint decisions_item_order_check check (item_order >= 1),
  -- Deferrable only so that one statement may swap two places; it is still checked at the end of every statement.
  add constraint decisions_item_order_key unique (organization_id, agenda_item_id, item_order) deferrable initially immediate,
  add constraint decisions_client_request_key unique (organization_id, issued_by_user_id, client_request_id);
drop index qarar_decisions.decisions_one_per_agenda_item_idx;
comment on column qarar_decisions.decisions.item_order is 'Place of the decision among those of its agenda item, from 1 without gaps.';

create table qarar_decisions.removed_decisions (
  decision_id uuid primary key,
  organization_id uuid not null references qarar_core.organizations(id) on delete restrict,
  decision_no text not null,
  meeting_id uuid not null references qarar_meetings.meetings(id) on delete restrict,
  agenda_item_id uuid not null references qarar_meetings.agenda_items(id) on delete restrict,
  decision_text text not null,
  removed_by_user_id uuid not null references qarar_iam.users(id) on delete restrict,
  removed_at timestamptz not null default clock_timestamp(),
  unique (organization_id, decision_no)
);
comment on table qarar_decisions.removed_decisions is 'Further decisions taken out of a running session: their numbers are never given again.';
alter table qarar_decisions.removed_decisions enable row level security;
revoke all on qarar_decisions.removed_decisions from public, anon, authenticated, service_role;
grant select, insert on qarar_decisions.removed_decisions to qarar_decisions_executor;
create policy "decisions module keeps removed decisions" on qarar_decisions.removed_decisions
  to qarar_decisions_executor using (true) with check (true);
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('removed_decisions', 'decisions', false) on conflict do nothing;

create or replace function qarar_decisions.next_decision_no(p_organization_id uuid)
returns text language plpgsql volatile security definer set search_path = pg_catalog as $$
declare v_year text := to_char(current_date, 'YYYY'); v_next integer;
begin
  if p_organization_id is null then raise exception using errcode = '22023', message = 'المؤسسة مطلوبة لترقيم القرار'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_organization_id::text || ':decision', 0));
  select coalesce(max(substring(n.decision_no from '^DEC-[0-9]{4}-([0-9]+)$')::integer), 0) + 1 into v_next
  from (
    select d.decision_no from qarar_decisions.decisions d where d.organization_id = p_organization_id
    union all
    select r.decision_no from qarar_decisions.removed_decisions r where r.organization_id = p_organization_id
  ) n
  where n.decision_no like 'DEC-' || v_year || '-%';
  return 'DEC-' || v_year || '-' || lpad(v_next::text, 6, '0');
end $$;

-- The item whose decisions are about to change, locked. An assignment takes the same lock, so a decision is never
-- removed while something is being assigned on it.
create function qarar_decisions.lock_item_for_arranging(p_agenda_item_id uuid)
returns qarar_meetings.agenda_items language plpgsql security definer set search_path = pg_catalog as $$
declare v_item qarar_meetings.agenda_items%rowtype; v_m qarar_meetings.meetings%rowtype;
begin
  select * into v_item from qarar_meetings.agenda_items
  where id = p_agenda_item_id and organization_id = qarar_iam.current_organization_id() for update;
  if v_item.id is null then raise exception using errcode = 'P0002', message = 'بند جدول الأعمال غير موجود.'; end if;
  select * into v_m from qarar_meetings.meetings where id = v_item.meeting_id and organization_id = v_item.organization_id;
  if not qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair', 'council_rapporteur']) then
    raise exception using errcode = '42501', message = 'إضافة قرارات الموضوع وترتيبها وحذفها من اختصاص رئيس المجلس ومقرره.';
  end if;
  if v_m.status <> 'in_progress' then
    raise exception using errcode = '55000', message = 'تُضاف قرارات الموضوع وتُرتَّب وتُحذف أثناء انعقاد الجلسة فقط.';
  end if;
  return v_item;
end $$;

create function qarar_decisions.add_agenda_item_decision(p_agenda_item_id uuid, p_decision_text text, p_client_request_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_item qarar_meetings.agenda_items%rowtype := qarar_decisions.lock_item_for_arranging(p_agenda_item_id);
  v_text text := btrim(coalesce(p_decision_text, ''));
  v_first qarar_decisions.decisions%rowtype;
  v_new qarar_decisions.decisions%rowtype;
  v_existing boolean := false;
begin
  if p_client_request_id is null then
    raise exception using errcode = '22023', message = 'تعذر تأمين الطلب. حدّث الصفحة ثم أعد المحاولة.';
  end if;
  if char_length(v_text) < 10 then
    raise exception using errcode = '22023', message = 'يجب ألا يقل نص القرار عن 10 أحرف.';
  end if;
  select * into v_new from qarar_decisions.decisions
  where organization_id = v_item.organization_id and issued_by_user_id = auth.uid() and client_request_id = p_client_request_id;
  if v_new.id is not null then
    if v_new.agenda_item_id <> v_item.id or v_new.decision_text <> v_text then
      raise exception using errcode = '23505', message = 'حُفظ هذا القرار من قبل بنص آخر. أغلق النافذة ثم عدّل القرار المحفوظ.';
    end if;
    v_existing := true;
  else
    select * into v_first from qarar_decisions.decisions
    where organization_id = v_item.organization_id and agenda_item_id = v_item.id and item_order = 1;
    if v_first.id is null then
      raise exception using errcode = '55000', message = 'صُغ القرار الأول للموضوع، ثم أضف قرارات أخرى.';
    end if;
    if exists (select 1 from qarar_decisions.decisions
               where organization_id = v_item.organization_id and agenda_item_id = v_item.id and btrim(decision_text) = v_text) then
      raise exception using errcode = '23505', message = 'هذا النص مسجّل في قرار آخر للموضوع نفسه.';
    end if;
    insert into qarar_decisions.decisions(
      organization_id, decision_no, topic_id, meeting_id, agenda_item_id, governance_unit_id,
      decision_text, decision_status, issued_by_user_id, requires_approval, outcome_kind, item_order, client_request_id
    ) values (
      v_item.organization_id, qarar_decisions.next_decision_no(v_item.organization_id), v_first.topic_id, v_first.meeting_id,
      v_item.id, v_first.governance_unit_id, v_text, 'ready_for_approval', auth.uid(), true, v_first.outcome_kind,
      (select max(item_order) + 1 from qarar_decisions.decisions
       where organization_id = v_item.organization_id and agenda_item_id = v_item.id),
      p_client_request_id
    ) returning * into v_new;
    perform qarar_audit.append_audit_log(v_item.organization_id, 'decisions.add', 'decisions', v_new.id,
      jsonb_build_object('meeting_id', v_item.meeting_id, 'agenda_item_id', v_item.id, 'item_order', v_new.item_order));
  end if;
  return jsonb_build_object('id', v_new.id, 'meeting_id', v_item.meeting_id, 'agenda_item_id', v_item.id,
    'decision_no', v_new.decision_no, 'decision_status', v_new.decision_status, 'outcome_kind', v_new.outcome_kind,
    'item_order', v_new.item_order, 'already_exists', v_existing);
end $$;

create function qarar_decisions.reorder_agenda_item_decisions(p_agenda_item_id uuid, p_decision_ids uuid[])
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_item qarar_meetings.agenda_items%rowtype := qarar_decisions.lock_item_for_arranging(p_agenda_item_id);
  v_current uuid[];
begin
  select array_agg(id order by id) into v_current from qarar_decisions.decisions
  where organization_id = v_item.organization_id and agenda_item_id = v_item.id;
  if v_current is distinct from (select array_agg(x order by x) from unnest(p_decision_ids) x) then
    raise exception using errcode = 'PT409', message = 'تغيّرت قرارات الموضوع من شاشة أخرى، فحُدّثت القائمة. أعد الترتيب.';
  end if;
  update qarar_decisions.decisions d set item_order = o.place
  from unnest(p_decision_ids) with ordinality o(id, place)
  where d.id = o.id and d.organization_id = v_item.organization_id and d.item_order <> o.place;
  if found then
    perform qarar_audit.append_audit_log(v_item.organization_id, 'decisions.reorder', 'agenda_items', v_item.id,
      jsonb_build_object('meeting_id', v_item.meeting_id, 'decision_ids', to_jsonb(p_decision_ids)));
  end if;
  return jsonb_build_object('meeting_id', v_item.meeting_id, 'agenda_item_id', v_item.id, 'decision_ids', to_jsonb(p_decision_ids));
end $$;

create function qarar_decisions.remove_agenda_item_decision(p_decision_id uuid, p_expected_updated_at timestamptz)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_item qarar_meetings.agenda_items%rowtype;
  v_item_id uuid;
  v_d qarar_decisions.decisions%rowtype;
begin
  select agenda_item_id into v_item_id from qarar_decisions.decisions where id = p_decision_id and organization_id = v_org;
  if v_item_id is null then
    select agenda_item_id into v_item_id from qarar_decisions.removed_decisions where decision_id = p_decision_id and organization_id = v_org;
  end if;
  if v_item_id is null then raise exception using errcode = 'P0002', message = 'القرار غير موجود.'; end if;
  v_item := qarar_decisions.lock_item_for_arranging(v_item_id);
  select * into v_d from qarar_decisions.decisions where id = p_decision_id and organization_id = v_org for update;
  if v_d.id is null then
    return jsonb_build_object('id', p_decision_id, 'meeting_id', v_item.meeting_id, 'agenda_item_id', v_item.id, 'already_removed', true);
  end if;
  if not exists (select 1 from qarar_decisions.decisions where organization_id = v_org and agenda_item_id = v_item.id and id <> v_d.id) then
    raise exception using errcode = '23514', message = 'هذا هو القرار الوحيد للموضوع، فلا يُحذف. عدّل نصه إن لزم.';
  end if;
  if v_d.decision_status not in ('draft', 'under_review', 'ready_for_approval') then
    raise exception using errcode = '23514', message = 'اعتُمد هذا القرار، فلا يُحذف.';
  end if;
  if exists (select 1 from qarar_meetings.meeting_assignments where decision_id = v_d.id and organization_id = v_org) then
    raise exception using errcode = '23514', message = 'سُجّل على هذا القرار تكليف، فلا يُحذف. عدّل نصه إن لزم.';
  end if;
  if p_expected_updated_at is null or p_expected_updated_at <> v_d.updated_at then
    raise exception using errcode = 'PT409', message = 'تغيّر القرار من شاشة أخرى، فحُدّثت القائمة. راجعه ثم أعد المحاولة.';
  end if;
  insert into qarar_decisions.removed_decisions(decision_id, organization_id, decision_no, meeting_id, agenda_item_id, decision_text, removed_by_user_id)
  values (v_d.id, v_org, v_d.decision_no, v_item.meeting_id, v_item.id, v_d.decision_text, auth.uid());
  begin
    delete from qarar_decisions.decisions where id = v_d.id and organization_id = v_org;
  exception when foreign_key_violation then
    raise exception using errcode = '23514', message = 'بُني على هذا القرار إجراء آخر، فلا يُحذف. عدّل نصه إن لزم.';
  end;
  update qarar_decisions.decisions set item_order = item_order - 1
  where organization_id = v_org and agenda_item_id = v_item.id and item_order > v_d.item_order;
  perform qarar_audit.append_audit_log(v_org, 'decisions.remove', 'decisions', v_d.id,
    jsonb_build_object('meeting_id', v_item.meeting_id, 'agenda_item_id', v_item.id, 'decision_no', v_d.decision_no,
      'previous_text', v_d.decision_text));
  return jsonb_build_object('id', v_d.id, 'meeting_id', v_item.meeting_id, 'agenda_item_id', v_item.id, 'already_removed', false);
end $$;

-- What the room may offer on each decision, decided here so no screen shows a button the commands above refuse.
create or replace function qarar_decisions.list_meeting_decisions(p_meeting_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', d.id,
    'decision_no', d.decision_no,
    'agenda_item_id', d.agenda_item_id,
    'item_order', d.item_order,
    'decision_text', d.decision_text,
    'decision_status', d.decision_status,
    'quorum_continuation', m.quorum_continuation,
    'outcome_kind', d.outcome_kind,
    'requires_approval', d.requires_approval,
    'updated_at', d.updated_at,
    'can_edit_text', editor.allowed
      and m.status in ('in_progress', 'waiting_for_minutes')
      and d.decision_status in ('draft', 'under_review', 'ready_for_approval', 'approved'),
    'can_arrange', editor.allowed and m.status = 'in_progress',
    'can_remove', editor.allowed and m.status = 'in_progress' and removal.blocker is null,
    'remove_blocked_reason', case when editor.allowed and m.status = 'in_progress' then removal.blocker end
  ) order by ai.agenda_order, d.item_order, d.created_at), '[]'::jsonb)
  from qarar_decisions.decisions d
  join qarar_meetings.meetings m on m.id = d.meeting_id
  left join qarar_meetings.agenda_items ai on ai.id = d.agenda_item_id and ai.organization_id = d.organization_id
  cross join lateral (
    select qarar_iam.has_unit_role_code(m.governance_unit_id, array['council_chair', 'council_rapporteur']) as allowed
  ) editor
  cross join lateral (
    select case
      when not exists (select 1 from qarar_decisions.decisions o
        where o.organization_id = d.organization_id and o.agenda_item_id = d.agenda_item_id and o.id <> d.id) then 'القرار الوحيد للموضوع لا يُحذف.'
      when d.decision_status not in ('draft', 'under_review', 'ready_for_approval') then 'اعتُمد هذا القرار، فلا يُحذف.'
      when exists (select 1 from qarar_meetings.meeting_assignments a
        where a.decision_id = d.id and a.organization_id = d.organization_id) then 'لا يُحذف: سُجّل عليه تكليف.'
    end as blocker
  ) removal
  where d.meeting_id = p_meeting_id
    and d.organization_id = qarar_iam.current_organization_id()
    and (qarar_iam.is_system_admin() or qarar_iam.has_permission('decisions.read', m.governance_unit_id))
$$;

-- 2. An assignment on a chosen decision -----------------------------------------------------------------------------

-- The decision an assignment is made on: the chosen one, or the item's only one for a screen opened before this change.
create function qarar_meetings.assignment_decision(p_agenda_item_id uuid, p_organization_id uuid, p_decision_id uuid)
returns qarar_decisions.decisions language plpgsql stable security definer set search_path = pg_catalog as $$
declare v_d qarar_decisions.decisions%rowtype;
begin
  if p_decision_id is null and (select count(*) from qarar_decisions.decisions
      where agenda_item_id = p_agenda_item_id and organization_id = p_organization_id) > 1 then
    raise exception using errcode = '23514', message = 'للموضوع أكثر من قرار. حدّث الصفحة ثم اختر القرار الذي يتبعه التكليف.';
  end if;
  select * into v_d from qarar_decisions.decisions
  where agenda_item_id = p_agenda_item_id and organization_id = p_organization_id and (p_decision_id is null or id = p_decision_id);
  if v_d.id is null and p_decision_id is not null then
    raise exception using errcode = 'P0002', message = 'القرار المختار لم يعد موجوداً. حدّث الصفحة ثم اختر قراراً آخر.';
  end if;
  return v_d;
end $$;

-- The two existing commands become the general ones, with the decision as an extra argument; their old signatures stay
-- as thin callers, so an open screen and the published contracts keep working.
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('qarar_meetings.propose_meeting_assignment(uuid,text,text,uuid,uuid,date,uuid,boolean)'::regprocedure);
  if strpos(v_def, 'qarar_meetings.propose_meeting_assignment(p_agenda_item_id uuid, ') = 0 or strpos(v_def, '  select id, decision_status into v_decision from qarar_decisions.decisions
  where agenda_item_id = v_item.id and organization_id = v_item.organization_id;') = 0 then
    raise exception 'the definition of propose_meeting_assignment is not the one this migration was written for';
  end if;
  v_def := replace(v_def, 'qarar_meetings.propose_meeting_assignment(p_agenda_item_id uuid, ', 'qarar_meetings.propose_item_assignment(p_agenda_item_id uuid, p_decision_id uuid, ');
  v_def := replace(v_def, '  select id, decision_status into v_decision from qarar_decisions.decisions
  where agenda_item_id = v_item.id and organization_id = v_item.organization_id;',
    '  select id, decision_status into v_decision
  from qarar_meetings.assignment_decision(v_item.id, v_item.organization_id, p_decision_id);');
  execute v_def;

  v_def := pg_get_functiondef('qarar_meetings.propose_meeting_assignment_batch(uuid,text,text,jsonb,date,uuid,boolean,uuid)'::regprocedure);
  if strpos(v_def, 'qarar_meetings.propose_meeting_assignment_batch(p_agenda_item_id uuid, ') = 0 or strpos(v_def, '  select id into v_decision_id from qarar_decisions.decisions
  where agenda_item_id=v_item.id and organization_id=v_org;') = 0
     or strpos(v_def, '    if v_batch.agenda_item_id<>p_agenda_item_id
') = 0 or strpos(v_def, 'v_assignment:=qarar_meetings.propose_meeting_assignment(
      p_agenda_item_id,p_title') = 0 then
    raise exception 'the definition of propose_meeting_assignment_batch is not the one this migration was written for';
  end if;
  v_def := replace(v_def, 'qarar_meetings.propose_meeting_assignment_batch(p_agenda_item_id uuid, ', 'qarar_meetings.propose_item_assignment_batch(p_agenda_item_id uuid, p_decision_id uuid, ');
  v_def := replace(v_def, '  select id into v_decision_id from qarar_decisions.decisions
  where agenda_item_id=v_item.id and organization_id=v_org;',
    '  select id into v_decision_id from qarar_meetings.assignment_decision(v_item.id,v_org,p_decision_id);');
  v_def := replace(v_def, '    if v_batch.agenda_item_id<>p_agenda_item_id
', '    if v_batch.agenda_item_id<>p_agenda_item_id
       or v_batch.decision_id<>coalesce(p_decision_id,v_batch.decision_id)
');
  v_def := replace(v_def, 'v_assignment:=qarar_meetings.propose_meeting_assignment(
      p_agenda_item_id,p_title', 'v_assignment:=qarar_meetings.propose_item_assignment(
      p_agenda_item_id,v_decision_id,p_title');
  execute v_def;
end $$;

create or replace function qarar_meetings.propose_meeting_assignment(p_agenda_item_id uuid, p_title text, p_description text, p_assigned_user_id uuid, p_assigned_unit_id uuid, p_due_date date, p_follow_up_user_id uuid, p_requires_evidence boolean)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
begin
  if qarar_iam.current_organization_id() is null then raise exception using errcode = 'P0002', message = 'البند غير موجود.'; end if;
  return qarar_meetings.propose_item_assignment(p_agenda_item_id, null, p_title, p_description, p_assigned_user_id, p_assigned_unit_id, p_due_date, p_follow_up_user_id, p_requires_evidence);
end $$;
create or replace function qarar_meetings.propose_meeting_assignment_batch(p_agenda_item_id uuid, p_title text, p_description text, p_selections jsonb, p_due_date date, p_follow_up_user_id uuid, p_requires_evidence boolean, p_client_request_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
begin
  if qarar_iam.current_organization_id() is null then raise exception using errcode = 'P0002', message = 'البند غير موجود.'; end if;
  return qarar_meetings.propose_item_assignment_batch(p_agenda_item_id, null, p_title, p_description, p_selections, p_due_date, p_follow_up_user_id, p_requires_evidence, p_client_request_id);
end $$;
create function qarar_meetings.propose_decision_assignment_batch(p_decision_id uuid, p_title text, p_description text, p_selections jsonb, p_due_date date, p_follow_up_user_id uuid, p_requires_evidence boolean, p_client_request_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare v_item uuid;
begin
  select agenda_item_id into v_item from qarar_decisions.decisions
  where id = p_decision_id and organization_id = qarar_iam.current_organization_id();
  if v_item is null then
    raise exception using errcode = 'P0002', message = 'القرار المختار غير موجود. حدّث الصفحة ثم اختر قراراً آخر.';
  end if;
  return qarar_meetings.propose_item_assignment_batch(v_item, p_decision_id, p_title, p_description, p_selections, p_due_date, p_follow_up_user_id, p_requires_evidence, p_client_request_id);
end $$;

-- 3. The minutes ----------------------------------------------------------------------------------------------------

-- The assignments of one decision as the minutes write them, then who carries them out; empty when there are none.
create function qarar_minutes.assignment_paragraphs(p_lines jsonb)
returns text language sql immutable security definer set search_path = pg_catalog as $$
  select coalesce(E'\n\n'||string_agg(E'- تكليف: '||(line->>'title_ar')||'. المكلَّف: '||coalesce(line->>'assignee_ar','غير محدد')||
    '. المتابع: '||coalesce(line->>'follow_up_ar','غير محدد')||case when line->>'due_date' is null then '. بلا موعد إنجاز محدد'
    else '. المدة: '||(line->>'duration_days')||' يوماً، حتى '||(line->>'due_date') end||
    case when (line->>'requires_evidence')::boolean then '. يتطلب أدلة إنجاز' else '' end||'.',E'\n' order by ord)||
    E'\n\n**جهة التنفيذ:** '||string_agg(distinct coalesce(line->>'assignee_ar','غير محدد'),'، '), '')
  from jsonb_array_elements(p_lines) with ordinality as lines(line,ord)
$$;

do $$
declare v_fn regprocedure := 'qarar_minutes.generate_meeting_minutes_draft(uuid)'::regprocedure;
begin
  perform pg_temp.edit_function('qarar_meetings.minutes_assignment_lines(uuid,uuid)', 'select a.id,a.assignment_batch_id,a.agenda_item_id,', 'select a.id,a.assignment_batch_id,a.agenda_item_id,a.decision_id,');
  perform pg_temp.edit_function('qarar_meetings.minutes_assignment_lines(uuid,uuid)', 'min(agenda_item_id::text)::uuid agenda_item_id,', 'min(agenda_item_id::text)::uuid agenda_item_id,min(decision_id::text)::uuid decision_id,');
  perform pg_temp.edit_function('qarar_meetings.minutes_assignment_lines(uuid,uuid)', '''agenda_item_id'',grouped.agenda_item_id,', '''agenda_item_id'',grouped.agenda_item_id,
    ''decision_id'',grouped.decision_id,');

  perform pg_temp.edit_function(v_fn, '  v_executors text;
', '  v_executors text;
  v_decisions integer;
');
  perform pg_temp.edit_function(v_fn, '      select * into v_decision from qarar_decisions.decisions d where d.agenda_item_id=(v_row->>''agenda_item_id'')::uuid limit 1;
', '      select count(*) into v_decisions from qarar_decisions.decisions d where d.agenda_item_id=(v_row->>''agenda_item_id'')::uuid;
');
  perform pg_temp.edit_function(v_fn, '        case when v_decision.id is not null then E''\n\n**القرار (''||(v_row->>''item_no'')||''):** ''||v_decision.decision_text
             when v_row->>''status''=''postponed'' then', '        case when v_decisions=0 and v_row->>''status''=''postponed'' then');
  perform pg_temp.edit_function(v_fn, '      select string_agg(E''- تكليف: ''||(line->>''title_ar'')||''. المكلَّف: ''||coalesce(line->>''assignee_ar'',''غير محدد'')||
        ''. المتابع: ''||coalesce(line->>''follow_up_ar'',''غير محدد'')||case when line->>''due_date'' is null then ''. بلا موعد إنجاز محدد''
        else ''. المدة: ''||(line->>''duration_days'')||'' يوماً، حتى ''||(line->>''due_date'') end||
        case when (line->>''requires_evidence'')::boolean then ''. يتطلب أدلة إنجاز'' else '''' end||''.'',E''\n'' order by ord),
        string_agg(distinct coalesce(line->>''assignee_ar'',''غير محدد''),''، '')
      into v_text, v_executors
      from jsonb_array_elements(v_assignments) with ordinality as lines(line,ord) where line->>''agenda_item_id''=v_row->>''agenda_item_id'';
      if v_text is not null then v_results := v_results||E''\n\n''||v_text||E''\n\n**جهة التنفيذ:** ''||v_executors; end if;',
  '      -- Each decision, then its own assignments. One decision keeps the topic''s number; several are numbered under it.
      for v_decision in select * from qarar_decisions.decisions d where d.agenda_item_id=(v_row->>''agenda_item_id'')::uuid order by d.item_order loop
        v_results := v_results||E''\n\n**القرار (''||(v_row->>''item_no'')||case when v_decisions>1 then ''-''||v_decision.item_order else '''' end||''):** ''||v_decision.decision_text||
          qarar_minutes.assignment_paragraphs(coalesce((select jsonb_agg(line order by ord) from jsonb_array_elements(v_assignments) with ordinality as lines(line,ord)
            where line->>''decision_id''=v_decision.id::text),''[]''::jsonb));
      end loop;');
  perform pg_temp.edit_function(v_fn, '  v_executors text;
', '');

-- 4. Readers that assumed one decision per item ----------------------------------------------------------------------

  perform pg_temp.edit_function('qarar_decisions.create_decision_from_voting_round(uuid,text,boolean)', '    and agenda_item_id = v_round.agenda_item_id;

  if v_existing', '    and agenda_item_id = v_round.agenda_item_id
    and item_order = 1;

  if v_existing');
  perform pg_temp.edit_function('qarar_decisions.record_agenda_item_decision(uuid,text)', 'where organization_id=v_org and agenda_item_id=v_item.id;', 'where organization_id=v_org and agenda_item_id=v_item.id and item_order=1;');
  perform pg_temp.edit_function('qarar_minutes.get_meeting_minutes(uuid)', ') order by d.created_at), ''[]''::jsonb) into v_decisions
  from qarar_decisions.decisions d', ') order by ai.agenda_order, d.item_order, d.created_at), ''[]''::jsonb) into v_decisions
  from qarar_decisions.decisions d
  left join qarar_meetings.agenda_items ai on ai.id = d.agenda_item_id and ai.organization_id = d.organization_id');
  perform pg_temp.edit_function('qarar_topics.get_topic_meeting_history(uuid)', 'order by d.created_at) from qarar_decisions.decisions d', 'order by d.item_order, d.created_at) from qarar_decisions.decisions d');
  perform pg_temp.edit_function('qarar_meetings.get_completed_meeting_record(uuid)', 'order by d.issued_at, d.created_at) from qarar_decisions.decisions d', 'order by d.item_order, d.created_at) from qarar_decisions.decisions d');
  perform pg_temp.edit_function('qarar_meetings.get_meeting_detail_before_direct_topics(uuid)', 'order by m.scheduled_date,d.created_at)', 'order by m.scheduled_date,d.meeting_id,d.item_order,d.created_at)');
  perform pg_temp.edit_function('qarar_meetings.opening_item_view(uuid,text)', 'order by d.issued_at, d.decision_no)', 'order by ai.agenda_order, d.item_order, d.decision_no)');
  perform pg_temp.edit_function('qarar_meetings.opening_item_view(uuid,text)', '  join qarar_topics.topics t on t.id = d.topic_id
  cross join lateral (', '  join qarar_topics.topics t on t.id = d.topic_id
  left join qarar_meetings.agenda_items ai on ai.id = d.agenda_item_id and ai.organization_id = d.organization_id
  cross join lateral (');
  perform pg_temp.edit_function('qarar_governance.get_topic_schedule_occurrences_v2(uuid)', 'order by d.created_at desc limit 1)', 'order by d.item_order limit 1),
      ''decisions'',(select coalesce(jsonb_agg(jsonb_build_object(''id'',d.id,''decision_no'',d.decision_no,''decision_status'',d.decision_status) order by d.item_order),''[]''::jsonb)
        from qarar_decisions.decisions d where d.agenda_item_id=occ.agenda_item_id and d.organization_id=v_org)');
  -- The topics list names one decision per topic: the first of its latest item.
  perform pg_temp.edit_function('qarar_governance.get_my_topics_follow_up_v2(date)', 'where x.organization_id=o and x.topic_id=s.id
', 'where x.organization_id=o and x.topic_id=s.id and x.item_order=1
');

  -- One row per item, not per decision: the join counted and settled the same topic once for every decision. The council
  -- decision was also written as the topic's regulation-routing decision, which refers to another table, so approving the
  -- minutes failed for every topic the vote had moved to the next council. The history keeps the decision numbers.
  perform pg_temp.edit_function('qarar_meetings.release_approved_agenda_topics_after_minutes(uuid,uuid)', '      d.id as decision_id,
      d.decision_no,
', '      (select string_agg(x.decision_no, ''، '' order by x.item_order) from qarar_decisions.decisions x
       where x.organization_id = ai.organization_id and x.agenda_item_id = ai.id) as decision_no,
');
  perform pg_temp.edit_function('qarar_meetings.release_approved_agenda_topics_after_minutes(uuid,uuid)', '    left join qarar_decisions.decisions d
      on d.organization_id = ai.organization_id
     and d.agenda_item_id = ai.id
', '');
  perform pg_temp.edit_function('qarar_meetings.release_approved_agenda_topics_after_minutes(uuid,uuid)', '           v_item.decision_id, p_actor_user_id', '           null, p_actor_user_id');
  perform pg_temp.edit_function('qarar_meetings.release_approved_agenda_topics_after_minutes(uuid,uuid)', ''' وصدور القرار '' ||', 'case when strpos(v_item.decision_no, ''،'') > 0 then '' وصدور القرارات '' else '' وصدور القرار '' end ||');
end $$;

-- The next council reads everything the previous one decided on the topic.
do $$
declare f text;
begin
  foreach f in array array['qarar_meetings.search_eligible_agenda_topics_governed_core(uuid,text,integer,integer)', 'qarar_meetings.search_live_governed_topics(uuid,text,integer,integer)'] loop
    perform pg_temp.edit_function(f::regprocedure, 'd.decision_no as source_decision_no,', 'coalesce(siblings.numbers, d.decision_no) as source_decision_no,');
    perform pg_temp.edit_function(f::regprocedure, 'd.decision_text as source_decision_text,', 'coalesce(siblings.texts, d.decision_text) as source_decision_text,');
    perform pg_temp.edit_function(f::regprocedure, '        where d.topic_id = t.id
          and d.organization_id = t.organization_id
', '        left join lateral (
          select string_agg(x.decision_no, ''، '' order by x.item_order) as numbers,
            string_agg(x.item_order || ''. '' || x.decision_text, E''\n'' order by x.item_order) as texts
          from qarar_decisions.decisions x
          where x.organization_id = d.organization_id and x.agenda_item_id = d.agenda_item_id
          having count(*) > 1
        ) siblings on true
        where d.topic_id = t.id
          and d.organization_id = t.organization_id
          and d.item_order = 1
');
  end loop;
end $$;

-- 5. Contracts, ownership and registration ---------------------------------------------------------------------------

create function api_v2.add_agenda_item_decision_v2(p_agenda_item_id uuid, p_decision_text text, p_client_request_id uuid)
returns jsonb language sql security definer set search_path = pg_catalog
as $$select qarar_decisions.add_agenda_item_decision($1,$2,$3)$$;
create function api_v2.reorder_agenda_item_decisions_v2(p_agenda_item_id uuid, p_decision_ids uuid[])
returns jsonb language sql security definer set search_path = pg_catalog
as $$select qarar_decisions.reorder_agenda_item_decisions($1,$2)$$;
create function api_v2.remove_agenda_item_decision_v2(p_decision_id uuid, p_expected_updated_at timestamptz)
returns jsonb language sql security definer set search_path = pg_catalog
as $$select qarar_decisions.remove_agenda_item_decision($1,$2)$$;
create function api_v2.propose_decision_assignment_batch_v2(p_decision_id uuid, p_title text, p_description text, p_selections jsonb, p_due_date date, p_follow_up_user_id uuid, p_requires_evidence boolean, p_client_request_id uuid)
returns jsonb language sql security definer set search_path = pg_catalog
as $$select qarar_meetings.propose_decision_assignment_batch($1,$2,$3,$4,$5,$6,$7,$8)$$;

do $$
declare r record;
begin
  for r in
    select p.oid::regprocedure as fn, n.nspname as schema_name, p.proname, pg_get_function_identity_arguments(p.oid) as args,
      split_part(n.nspname, '_', 2) as module_code
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname, p.proname) in (
      ('qarar_decisions','next_decision_no'), ('qarar_decisions','list_meeting_decisions'), ('qarar_decisions','lock_item_for_arranging'),
      ('qarar_decisions','add_agenda_item_decision'), ('qarar_decisions','reorder_agenda_item_decisions'), ('qarar_decisions','remove_agenda_item_decision'),
      ('qarar_meetings','assignment_decision'), ('qarar_meetings','propose_item_assignment'), ('qarar_meetings','propose_item_assignment_batch'),
      ('qarar_meetings','propose_decision_assignment_batch'), ('qarar_minutes','assignment_paragraphs'))
  loop
    execute format('alter function %s owner to %I', r.fn, 'qarar_' || r.module_code || '_executor');
    if r.proname <> 'list_meeting_decisions' then
      execute format('revoke all on function %s from public, anon, authenticated, service_role', r.fn);
    end if;
    if r.proname in ('add_agenda_item_decision', 'reorder_agenda_item_decisions', 'remove_agenda_item_decision', 'propose_decision_assignment_batch') then
      execute format('grant execute on function %s to qarar_api_executor', r.fn);
    end if;
    insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
    values (r.fn::oid, r.proname, r.args, r.module_code, r.schema_name, false)
    on conflict do nothing;
  end loop;
  for r in
    select p.oid::regprocedure as fn, p.proname, pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p where p.pronamespace = 'api_v2'::regnamespace
      and p.proname in ('add_agenda_item_decision_v2', 'reorder_agenda_item_decisions_v2', 'remove_agenda_item_decision_v2', 'propose_decision_assignment_batch_v2')
  loop
    execute format('alter function %s owner to qarar_api_executor', r.fn);
    execute format('revoke all on function %s from public, anon, service_role', r.fn);
    execute format('grant execute on function %s to authenticated', r.fn);
    insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
    values ('v2', r.proname, case when r.proname like 'propose%' then 'qarar_meetings' else 'qarar_decisions' end,
      regexp_replace(r.proname, '_v2$', ''), r.args, case when r.proname like 'propose%' then 'meetings' else 'decisions' end, 'authenticated')
    on conflict (api_version, contract_name, identity_arguments) do nothing;
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;
