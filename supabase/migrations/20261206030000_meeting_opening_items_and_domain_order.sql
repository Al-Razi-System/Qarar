-- Every meeting opens with three procedural items (approve the agenda, approve the previous minutes,
-- follow up the previous decisions) that are not topics and carry no separate vote, and the agenda
-- follows the order of the topic domains. Impact map: docs/engineering/impact/MEETING_OPENING_ITEMS_20261206_AR.md
begin;

create table qarar_meetings.meeting_opening_items (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  meeting_id uuid not null,
  item_key text not null check (item_key in ('agenda_approval','previous_minutes_approval','previous_decisions_follow_up')),
  item_order integer not null check (item_order between 1 and 3),
  status text not null default 'pending' check (status in ('pending','done')),
  completed_at timestamptz,
  completed_by_user_id uuid,
  created_at timestamptz not null default now(),
  check ((status = 'done') = (completed_at is not null)),
  unique (meeting_id, item_key),
  unique (meeting_id, item_order),
  foreign key (meeting_id, organization_id) references qarar_meetings.meetings(id, organization_id) on delete cascade
);
alter table qarar_meetings.meeting_opening_items enable row level security;
alter table qarar_meetings.meeting_opening_items force row level security;
revoke all on qarar_meetings.meeting_opening_items from public, anon, authenticated, service_role;
grant select, insert, update on qarar_meetings.meeting_opening_items to qarar_meetings_executor;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('meeting_opening_items', 'meetings', false) on conflict do nothing;

create function qarar_meetings.seed_meeting_opening_items(p_meeting_id uuid)
returns void language plpgsql security definer set search_path = pg_catalog as $$
begin
  insert into qarar_meetings.meeting_opening_items(organization_id, meeting_id, item_key, item_order)
  select m.organization_id, m.id, k.item_key, k.item_order
  from qarar_meetings.meetings m
  cross join (values ('agenda_approval', 1), ('previous_minutes_approval', 2), ('previous_decisions_follow_up', 3)) k(item_key, item_order)
  where m.id = p_meeting_id
  on conflict (meeting_id, item_key) do nothing;
end $$;

create function qarar_meetings.seed_meeting_opening_items_trigger()
returns trigger language plpgsql security definer set search_path = pg_catalog as $$
begin
  perform qarar_meetings.seed_meeting_opening_items(new.id);
  return null;
end $$;
create trigger meetings_seed_opening_items after insert on qarar_meetings.meetings
for each row execute function qarar_meetings.seed_meeting_opening_items_trigger();

-- Meetings that already exist and are not finished get the same three items.
select qarar_meetings.seed_meeting_opening_items(id) from qarar_meetings.meetings
where status not in ('closed', 'archived', 'cancelled');

-- Reading the domain of a topic crosses into the governance module; read access only.
grant select on qarar_governance.topic_type_versions_v2, qarar_governance.topic_classifications_v2 to qarar_meetings_executor;
insert into qarar_architecture.module_table_read_allowlist(source_module, target_schema, table_name, rationale) values
  ('meetings', 'qarar_governance', 'topic_type_versions_v2', 'The agenda follows the order of the domain a topic''s type belongs to.'),
  ('meetings', 'qarar_governance', 'topic_classifications_v2', 'The agenda follows the order of the topic domains.')
on conflict do nothing;

-- The sort position of the domain a topic belongs to. A topic with no typed domain (direct or old
-- topics) belongs to the last system domain, «ما يستجد من أعمال».
create function qarar_meetings.topic_domain_sort(p_organization_id uuid, p_topic_id uuid)
returns integer language sql stable security definer set search_path = pg_catalog as $$
  select coalesce(
    (select c.sort_order from qarar_topics.topics t
       join qarar_governance.topic_type_versions_v2 v on v.id = t.topic_type_version_id and v.organization_id = t.organization_id
       join qarar_governance.topic_classifications_v2 c on c.id = v.classification_id and c.organization_id = v.organization_id
      where t.id = p_topic_id and t.organization_id = p_organization_id),
    (select e.sort_order from qarar_governance.topic_classifications_v2 e
      where e.organization_id = p_organization_id and e.system_key = 'emerging'),
    2147483647)
$$;

-- Renumber the agenda: domain first, then the order the council already chose inside the domain.
-- Only while the agenda can still be edited; a meeting in progress keeps the numbers it has.
create function qarar_meetings.normalize_agenda_order(p_meeting_id uuid)
returns void language plpgsql security definer set search_path = pg_catalog as $$
declare v_offset integer;
begin
  if not exists (select 1 from qarar_meetings.meetings where id = p_meeting_id and status in ('draft', 'scheduled')) then return; end if;
  select coalesce(max(agenda_order), 0) + count(*) + 1 into v_offset from qarar_meetings.agenda_items where meeting_id = p_meeting_id;
  update qarar_meetings.agenda_items set agenda_order = agenda_order + v_offset where meeting_id = p_meeting_id;
  with ordered as (
    select ai.id, row_number() over (order by qarar_meetings.topic_domain_sort(ai.organization_id, ai.topic_id), ai.agenda_order, ai.id)::integer n
    from qarar_meetings.agenda_items ai where ai.meeting_id = p_meeting_id
  )
  update qarar_meetings.agenda_items ai set agenda_order = o.n from ordered o where ai.id = o.id;
end $$;

create function qarar_meetings.normalize_agenda_after_insert()
returns trigger language plpgsql security definer set search_path = pg_catalog as $$
declare r record;
begin
  for r in select distinct meeting_id from new_rows loop
    perform qarar_meetings.normalize_agenda_order(r.meeting_id);
  end loop;
  return null;
end $$;
create trigger agenda_items_normalize_order after insert on qarar_meetings.agenda_items
referencing new table as new_rows for each statement execute function qarar_meetings.normalize_agenda_after_insert();

-- Reordering keeps the council's order inside each domain; the domain order always wins.
create or replace function qarar_meetings.reorder_agenda_items(p_meeting_id uuid, p_ordered_item_ids uuid[], p_expected_meeting_updated_at timestamp with time zone)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_m qarar_meetings.meetings%rowtype;v_count int;v_offset int;
begin
 select * into v_m from qarar_meetings.meetings where id=p_meeting_id and organization_id=qarar_iam.current_organization_id() for update;
 if v_m.id is null then raise exception 'meeting not found'; end if;
 perform qarar_iam.assert_permission('agenda.manage',v_m.governance_unit_id);
 if v_m.status not in('draft','scheduled') then raise exception 'agenda is locked in meeting status %',v_m.status; end if;
 if p_expected_meeting_updated_at is null or p_expected_meeting_updated_at<>v_m.updated_at then raise exception 'meeting was modified; refresh agenda' using errcode='PT409'; end if;
 select count(*),coalesce(max(agenda_order),0)+count(*)+1 into v_count,v_offset
 from qarar_meetings.agenda_items where meeting_id=v_m.id;
 if cardinality(coalesce(p_ordered_item_ids,array[]::uuid[]))<>v_count
 or (select count(distinct x) from unnest(coalesce(p_ordered_item_ids,array[]::uuid[]))x)<>v_count
 or exists(select 1 from unnest(coalesce(p_ordered_item_ids,array[]::uuid[]))x left join qarar_meetings.agenda_items ai on ai.id=x and ai.meeting_id=v_m.id where ai.id is null)
 then raise exception 'ordered item ids must contain every agenda item exactly once'; end if;
 update qarar_meetings.agenda_items set agenda_order=agenda_order+v_offset where meeting_id=v_m.id;
 update qarar_meetings.agenda_items ai set agenda_order=o.ord from unnest(p_ordered_item_ids) with ordinality o(id,ord) where ai.id=o.id and ai.meeting_id=v_m.id;
 perform qarar_meetings.normalize_agenda_order(v_m.id);
 update qarar_meetings.meetings set updated_at=now() where id=v_m.id;
 perform qarar_audit.append_audit_log(v_m.organization_id,'agenda.reorder','meetings',v_m.id,jsonb_build_object('ordered_item_ids',p_ordered_item_ids));
 return qarar_meetings.get_meeting_detail(v_m.id)->'agenda_items';
end $function$;

-- Ungated builder: the structure the agenda and the minutes follow. Callers have already proved access.
create function qarar_meetings.meeting_agenda_structure(p_meeting_id uuid)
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
        'title_ar', case o.item_key when 'agenda_approval' then 'قراءة وإقرار جدول الأعمال'
          when 'previous_minutes_approval' then 'قراءة وإقرار محضر الاجتماع السابق' else 'متابعة تنفيذ القرارات السابقة' end) order by o.item_order)
      from qarar_meetings.meeting_opening_items o left join qarar_iam.users u on u.id = o.completed_by_user_id
      where o.meeting_id = v_m.id), '[]'::jsonb),
    'can_complete_opening', v_m.status = 'in_progress'
      and (qarar_iam.is_system_admin() or qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair', 'council_rapporteur']))
  );
end $$;

create function qarar_meetings.get_meeting_agenda_structure(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
begin
  if auth.uid() is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  perform qarar_meetings.get_meeting_detail(p_meeting_id);
  return qarar_meetings.meeting_agenda_structure(p_meeting_id);
end $$;

create function qarar_meetings.complete_meeting_opening_item(p_meeting_id uuid, p_item_key text)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare v_m qarar_meetings.meetings%rowtype; v_item qarar_meetings.meeting_opening_items%rowtype; actor uuid := auth.uid();
begin
  if actor is null then raise exception using errcode = '42501', message = 'يلزم تسجيل الدخول.'; end if;
  select * into v_m from qarar_meetings.meetings where id = p_meeting_id and organization_id = qarar_iam.current_organization_id() for update;
  if v_m.id is null then raise exception using errcode = 'P0002', message = 'الاجتماع غير موجود.'; end if;
  if not qarar_iam.has_unit_role_code(v_m.governance_unit_id, array['council_chair', 'council_rapporteur']) then
    raise exception using errcode = '42501', message = 'إقرار بنود الافتتاح من اختصاص رئيس المجلس ومقرره.';
  end if;
  if v_m.status <> 'in_progress' then
    raise exception using errcode = '23514', message = 'تُقرّ بنود الافتتاح أثناء انعقاد الاجتماع فقط.';
  end if;
  select * into v_item from qarar_meetings.meeting_opening_items where meeting_id = v_m.id and item_key = p_item_key for update;
  if v_item.id is null then raise exception using errcode = 'P0002', message = 'بند الافتتاح غير موجود.'; end if;
  if v_item.status = 'pending' then
    update qarar_meetings.meeting_opening_items set status = 'done', completed_at = clock_timestamp(), completed_by_user_id = actor where id = v_item.id;
    perform qarar_audit.append_audit_log(v_m.organization_id, 'meetings.opening_item.complete', 'meetings', v_m.id,
      jsonb_build_object('item_key', p_item_key));
  end if;
  return qarar_meetings.meeting_agenda_structure(v_m.id);
end $$;

-- Ownership, privileges and registries.
alter function qarar_meetings.seed_meeting_opening_items(uuid) owner to qarar_meetings_executor;
alter function qarar_meetings.seed_meeting_opening_items_trigger() owner to qarar_meetings_executor;
alter function qarar_meetings.topic_domain_sort(uuid, uuid) owner to qarar_meetings_executor;
alter function qarar_meetings.normalize_agenda_order(uuid) owner to qarar_meetings_executor;
alter function qarar_meetings.normalize_agenda_after_insert() owner to qarar_meetings_executor;
alter function qarar_meetings.meeting_agenda_structure(uuid) owner to qarar_meetings_executor;
alter function qarar_meetings.get_meeting_agenda_structure(uuid) owner to qarar_meetings_executor;
alter function qarar_meetings.complete_meeting_opening_item(uuid, text) owner to qarar_meetings_executor;
revoke all on function
  qarar_meetings.seed_meeting_opening_items(uuid), qarar_meetings.seed_meeting_opening_items_trigger(),
  qarar_meetings.topic_domain_sort(uuid, uuid), qarar_meetings.normalize_agenda_order(uuid),
  qarar_meetings.normalize_agenda_after_insert(), qarar_meetings.meeting_agenda_structure(uuid),
  qarar_meetings.get_meeting_agenda_structure(uuid), qarar_meetings.complete_meeting_opening_item(uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function qarar_meetings.get_meeting_agenda_structure(uuid), qarar_meetings.complete_meeting_opening_item(uuid, text)
  to qarar_api_executor;

create function api_v2.get_meeting_agenda_structure_v2(p_meeting_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$ select qarar_meetings.get_meeting_agenda_structure($1) $$;
create function api_v2.complete_meeting_opening_item_v2(p_meeting_id uuid, p_item_key text)
returns jsonb language sql security definer set search_path = pg_catalog as $$ select qarar_meetings.complete_meeting_opening_item($1, $2) $$;
alter function api_v2.get_meeting_agenda_structure_v2(uuid) owner to qarar_api_executor;
alter function api_v2.complete_meeting_opening_item_v2(uuid, text) owner to qarar_api_executor;
revoke all on function api_v2.get_meeting_agenda_structure_v2(uuid), api_v2.complete_meeting_opening_item_v2(uuid, text) from public, anon, service_role;
grant execute on function api_v2.get_meeting_agenda_structure_v2(uuid), api_v2.complete_meeting_opening_item_v2(uuid, text) to authenticated;

insert into qarar_architecture.function_registry(function_oid, function_name, identity_arguments, module_code, owning_schema, is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'meetings', 'qarar_meetings', false
from pg_proc p where p.pronamespace = 'qarar_meetings'::regnamespace
  and p.proname in ('seed_meeting_opening_items', 'seed_meeting_opening_items_trigger', 'topic_domain_sort', 'normalize_agenda_order',
                    'normalize_agenda_after_insert', 'meeting_agenda_structure', 'get_meeting_agenda_structure', 'complete_meeting_opening_item')
on conflict (function_name, identity_arguments) do update
set function_oid = excluded.function_oid, module_code = excluded.module_code, owning_schema = excluded.owning_schema;

insert into qarar_architecture.api_contract_registry(api_version, contract_name, implementation_schema, implementation_name, identity_arguments, module_code, audience)
select 'v2', p.proname, 'qarar_meetings', regexp_replace(p.proname::text, '_v2$', ''), pg_get_function_identity_arguments(p.oid), 'meetings', 'authenticated'
from pg_proc p where p.pronamespace = 'api_v2'::regnamespace and p.proname in ('get_meeting_agenda_structure_v2', 'complete_meeting_opening_item_v2');

notify pgrst, 'reload schema';
commit;
