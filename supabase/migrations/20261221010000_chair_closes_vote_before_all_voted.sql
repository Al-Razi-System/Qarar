-- The council chair may close a vote before every eligible member voted, with a written reason and no quorum
-- condition, and may set approve, reject or abstain for each member who did not vote or leave them «did not vote».
-- A vote set by the chair is marked as the chair's, and every such closure is kept on the council.
-- Owner decisions (21 December 2026), after MTG-2026-000004 stayed open five days with six members not voting.
-- Impact map: docs/engineering/impact/CHAIR_CLOSES_VOTE_BEFORE_ALL_VOTED_20261221_AR.md
begin;

alter table qarar_voting.votes
  add column cast_by text not null default 'member',
  add column assigned_by_user_id uuid references qarar_iam.users(id) on delete restrict;
alter table qarar_voting.votes add constraint votes_cast_by_check check (cast_by in ('member','chair')
  and ((cast_by = 'member') = (assigned_by_user_id is null)));

create table qarar_voting.chair_vote_closures (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references qarar_core.organizations(id) on delete restrict,
  voting_round_id uuid not null unique references qarar_voting.voting_rounds(id) on delete restrict,
  meeting_id uuid not null references qarar_meetings.meetings(id) on delete restrict,
  governance_unit_id uuid not null references qarar_core.governance_units(id) on delete restrict,
  agenda_item_id uuid not null references qarar_meetings.agenda_items(id) on delete restrict,
  topic_id uuid references qarar_topics.topics(id) on delete restrict,
  closed_by_user_id uuid not null references qarar_iam.users(id) on delete restrict,
  reason text not null check (char_length(btrim(reason)) >= 10),
  eligible_count integer not null check (eligible_count >= 0),
  self_cast_count integer not null check (self_cast_count >= 0),
  missing jsonb not null check (jsonb_typeof(missing) = 'array' and jsonb_array_length(missing) > 0),
  result text not null,
  created_at timestamptz not null default clock_timestamp()
);
create index chair_vote_closures_unit_idx on qarar_voting.chair_vote_closures(governance_unit_id, created_at desc);
alter table qarar_voting.chair_vote_closures owner to qarar_voting_executor;
alter table qarar_voting.chair_vote_closures enable row level security;
revoke all on qarar_voting.chair_vote_closures from public, anon, authenticated, service_role;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('chair_vote_closures', 'voting', false) on conflict do nothing;

create function qarar_voting.close_voting_round_by_chair(p_voting_round_id uuid, p_reason text, p_assignments jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
  v_org uuid := qarar_iam.current_organization_id(); v_actor uuid := auth.uid();
  v_r qarar_voting.voting_rounds%rowtype; v_unit uuid; v_topic uuid; v_missing jsonb; v_value text;
  v_item jsonb; v_self integer; v_result jsonb; v_m record;
begin
  if v_org is null or v_actor is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول.'; end if;
  select * into v_r from qarar_voting.voting_rounds where id = p_voting_round_id and organization_id = v_org for update;
  if v_r.id is null then raise exception using errcode='P0002', message='جولة التصويت غير موجودة.'; end if;
  select m.governance_unit_id into v_unit from qarar_meetings.meetings m where m.id = v_r.meeting_id and m.organization_id = v_org;
  if not qarar_iam.has_unit_role_code(v_unit, array['council_chair']) then
    raise exception using errcode='42501', message='إغلاق التصويت قبل اكتمال الأصوات من اختصاص رئيس المجلس.';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception using errcode='22023', message='اكتب سبب إغلاق التصويت قبل اكتمال الأصوات في عشرة أحرف على الأقل.';
  end if;
  if v_r.status <> 'open' then raise exception using errcode='55000', message='جولة التصويت ليست مفتوحة.'; end if;
  if p_assignments is null or jsonb_typeof(p_assignments) <> 'array' then
    raise exception using errcode='22023', message='تعذر قراءة أصوات من لم يصوّت.';
  end if;

  -- Who has not voted, and what the chair set for each (none when not given).
  select coalesce(jsonb_agg(jsonb_build_object('user_id', e.user_id, 'membership_id', e.membership_id,
           'full_name_ar', u.full_name_ar, 'assigned', 'none') order by u.full_name_ar), '[]'::jsonb)
    into v_missing
  from qarar_voting.voting_eligible_members e join qarar_iam.users u on u.id = e.user_id
  where e.voting_round_id = v_r.id
    and not exists (select 1 from qarar_voting.votes v where v.voting_round_id = v_r.id and v.user_id = e.user_id);
  if jsonb_array_length(v_missing) = 0 then
    raise exception using errcode='55000', message='صوّت جميع الأعضاء؛ أغلق التصويت بالطريقة المعتادة.';
  end if;
  for v_item in select * from jsonb_array_elements(p_assignments) loop
    v_value := v_item->>'vote';
    if v_value is null or v_value not in ('approve','reject','abstain','none') then
      raise exception using errcode='22023', message='صوت الرئيس عن العضو: موافق أو غير موافق أو ممتنع أو لم يصوّت.';
    end if;
    if not exists (select 1 from jsonb_array_elements(v_missing) m where m->>'user_id' = v_item->>'user_id') then
      raise exception using errcode='22023', message='يحدد الرئيس الصوت لمن لم يصوّت من الأعضاء المؤهلين فقط.';
    end if;
  end loop;
  select coalesce(jsonb_agg(m || jsonb_build_object('assigned', coalesce((select a->>'vote' from jsonb_array_elements(p_assignments) a
           where a->>'user_id' = m->>'user_id' limit 1), 'none'))), '[]'::jsonb)
    into v_missing from jsonb_array_elements(v_missing) m;

  select count(*)::integer into v_self from qarar_voting.votes where voting_round_id = v_r.id;
  select topic_id into v_topic from qarar_meetings.agenda_items where id = v_r.agenda_item_id;
  for v_m in select m from jsonb_array_elements(v_missing) m where m->>'assigned' <> 'none' loop
    insert into qarar_voting.votes(organization_id, meeting_id, topic_id, user_id, membership_id, vote_value, voting_round_id,
      cast_by, assigned_by_user_id, vote_note)
    values (v_org, v_r.meeting_id, v_topic, (v_m.m->>'user_id')::uuid, (v_m.m->>'membership_id')::uuid, v_m.m->>'assigned', v_r.id,
      'chair', v_actor, 'حدّده رئيس المجلس عند إغلاق التصويت قبل اكتمال الأصوات');
  end loop;

  v_result := qarar_voting.close_voting_round_after_full_participation(v_r.id,
    'أُغلق التصويت بقرار رئيس المجلس قبل اكتمال الأصوات: ' || btrim(p_reason));
  insert into qarar_voting.chair_vote_closures(organization_id, voting_round_id, meeting_id, governance_unit_id, agenda_item_id,
    topic_id, closed_by_user_id, reason, eligible_count, self_cast_count, missing, result)
  values (v_org, v_r.id, v_r.meeting_id, v_unit, v_r.agenda_item_id, v_topic, v_actor, btrim(p_reason),
    (select count(*) from qarar_voting.voting_eligible_members where voting_round_id = v_r.id), v_self,
    (select jsonb_agg(m - 'membership_id') from jsonb_array_elements(v_missing) m), v_result->>'result');
  perform qarar_audit.append_audit_log(v_org, 'voting.chair_closed_early', 'voting_rounds', v_r.id,
    jsonb_build_object('reason', btrim(p_reason), 'self_cast_count', v_self, 'missing', v_missing, 'result', v_result->>'result'));
  return v_result || jsonb_build_object('closed_by_chair', true, 'missing_count', jsonb_array_length(v_missing));
end $$;

-- Every early closure on a council: how many, and each with its reason and who did not vote.
create function qarar_voting.list_chair_vote_closures(p_governance_unit_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare v_org uuid := qarar_iam.current_organization_id(); v_items jsonb;
begin
  if v_org is null or auth.uid() is null or not (qarar_iam.is_system_admin()
     or qarar_iam.has_unit_role_code(p_governance_unit_id, array['council_chair','council_rapporteur'])) then
    raise exception using errcode='42501', message='سجل إغلاق التصويت من اختصاص رئيس المجلس ومقرره.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'closed_at', c.created_at, 'reason', c.reason,
      'meeting_id', c.meeting_id, 'meeting_no', m.meeting_no, 'meeting_title', m.title_ar,
      'topic_title', t.title_ar, 'agenda_order', a.agenda_order, 'result', c.result,
      'eligible_count', c.eligible_count, 'self_cast_count', c.self_cast_count, 'missing', c.missing,
      'closed_by_name_ar', u.full_name_ar) order by c.created_at desc), '[]'::jsonb)
    into v_items
  from qarar_voting.chair_vote_closures c
  join qarar_meetings.meetings m on m.id = c.meeting_id
  join qarar_meetings.agenda_items a on a.id = c.agenda_item_id
  left join qarar_topics.topics t on t.id = c.topic_id
  join qarar_iam.users u on u.id = c.closed_by_user_id
  where c.organization_id = v_org and c.governance_unit_id = p_governance_unit_id;
  return jsonb_build_object('count', jsonb_array_length(v_items), 'items', v_items);
end $$;

alter function qarar_voting.close_voting_round_by_chair(uuid,text,jsonb) owner to qarar_voting_executor;
alter function qarar_voting.list_chair_vote_closures(uuid) owner to qarar_voting_executor;
revoke all on function qarar_voting.close_voting_round_by_chair(uuid,text,jsonb), qarar_voting.list_chair_vote_closures(uuid)
  from public, anon, authenticated, service_role;
grant execute on function qarar_voting.close_voting_round_by_chair(uuid,text,jsonb), qarar_voting.list_chair_vote_closures(uuid) to qarar_api_executor;

create function api_v2.close_voting_round_by_chair_v2(p_voting_round_id uuid, p_reason text, p_assignments jsonb)
returns jsonb language sql security definer set search_path = pg_catalog as $$select qarar_voting.close_voting_round_by_chair($1,$2,$3)$$;
create function api_v2.list_chair_vote_closures_v2(p_governance_unit_id uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog as $$select qarar_voting.list_chair_vote_closures($1)$$;
do $$
declare f text;
begin
  foreach f in array array['api_v2.close_voting_round_by_chair_v2(uuid,text,jsonb)', 'api_v2.list_chair_vote_closures_v2(uuid)'] loop
    execute format('alter function %s owner to qarar_api_executor', f);
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid, p.proname, pg_get_function_identity_arguments(p.oid), 'voting', 'qarar_voting', false
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'qarar_voting' and p.proname in ('close_voting_round_by_chair','list_chair_vote_closures')
on conflict (function_oid) do nothing;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values
  ('v2','close_voting_round_by_chair_v2','qarar_voting','close_voting_round_by_chair','p_voting_round_id uuid, p_reason text, p_assignments jsonb','voting','authenticated'),
  ('v2','list_chair_vote_closures_v2','qarar_voting','list_chair_vote_closures','p_governance_unit_id uuid','voting','authenticated')
on conflict (api_version,contract_name,identity_arguments) do nothing;

notify pgrst,'reload schema';
commit;
