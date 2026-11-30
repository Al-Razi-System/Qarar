-- System administrators need an organization-wide read-only view in the performance centre even when
-- they do not lead a council and have no explicit oversight assignment. This does not grant any council
-- command authority. Impact map: docs/engineering/impact/COUNCIL_PERFORMANCE_FOLLOW_UP_20261113_AR.md
begin;

create function qarar_iam.performance_council_scope_v2(p_org uuid, p_user uuid)
returns setof uuid language sql stable security definer set search_path=pg_catalog
as $$
  select g.id
  from qarar_iam.users u
  join qarar_core.governance_units g on g.organization_id=u.organization_id and g.status<>'archived'
  join qarar_core.governance_unit_types t on t.id=g.unit_type_id and t.organization_id=g.organization_id and t.is_council_type
  where u.id=p_user and u.organization_id=p_org and u.status='active' and u.is_system_admin
  union
  select qarar_iam.led_council_ids(p_org, p_user)
  union
  select c.council_id from qarar_iam.overseen_councils(p_user) c
$$;
alter function qarar_iam.performance_council_scope_v2(uuid,uuid) owner to qarar_iam_executor;
revoke all on function qarar_iam.performance_council_scope_v2(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function qarar_iam.performance_council_scope_v2(uuid,uuid) to qarar_governance_executor;
insert into qarar_architecture.module_function_execute_allowlist(source_module,target_schema,function_name,identity_arguments,rationale)
values ('governance','qarar_iam','performance_council_scope_v2','p_org uuid, p_user uuid',
  'Performance centre scope: organization-wide read-only visibility for system administrators, otherwise led or explicitly overseen councils.')
on conflict do nothing;

create or replace function qarar_governance.get_my_oversight_overview_v2(p_academic_year date default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog
as $$
declare o uuid := qarar_iam.current_organization_id(); u uuid := auth.uid(); y date; led uuid[]; followed uuid[]; scope uuid[]; rows jsonb;
begin
  if u is null or o is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول'; end if;
  y := qarar_governance.oversight_academic_year(o, p_academic_year);
  led := coalesce(array(select qarar_iam.led_council_ids(o, u)), '{}');
  followed := coalesce(array(select distinct c.council_id from qarar_iam.overseen_councils(u) c), '{}');
  scope := coalesce(array(select qarar_iam.performance_council_scope_v2(o, u)), '{}');
  select coalesce(jsonb_agg(r || jsonb_build_object('leads', (r->>'id')::uuid=any(led), 'follows', (r->>'id')::uuid=any(followed))
      order by array_position(array['stalled','attention','regular','inactive'], r->>'state'), r->>'name_ar'), '[]')
    into rows from qarar_governance.oversight_council_rows_v2(o, scope, y) r;
  return jsonb_build_object('academic_year_start', y,
    'academic_years', coalesce((select jsonb_agg(d order by d desc) from (select distinct m.academic_year_start d
      from qarar_meetings.meetings m where m.organization_id=o and m.academic_year_start is not null) q), '[]'),
    'summary', jsonb_build_object('total', jsonb_array_length(rows),
      'regular', (select count(*) from jsonb_array_elements(rows) r where r->>'state'='regular'),
      'attention', (select count(*) from jsonb_array_elements(rows) r where r->>'state'='attention'),
      'stalled', (select count(*) from jsonb_array_elements(rows) r where r->>'state'='stalled'),
      'inactive', (select count(*) from jsonb_array_elements(rows) r where r->>'state'='inactive')),
    'councils', rows, 'generated_at', now());
end;
$$;

create or replace function qarar_governance.get_my_topics_follow_up_v2(p_academic_year date default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog
as $$
declare o uuid := qarar_iam.current_organization_id(); u uuid := auth.uid(); y date; scope uuid[];
  today date := (now() at time zone 'Asia/Riyadh')::date; result jsonb;
begin
  if u is null or o is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول'; end if;
  y := qarar_governance.oversight_academic_year(o, p_academic_year);
  scope := coalesce(array(select qarar_iam.performance_council_scope_v2(o, u)), '{}');
  with base as (
    select t.id, t.topic_no, t.title_ar, t.status, t.created_at, t.updated_at, coalesce(t.governance_source, 'legacy') governance_source,
      cat.name_ar category_name_ar, i.status instance_status, i.completed_at,
      st.assigned_unit_id step_unit_id, st.opened_at step_opened_at, st.sequence_no step_no,
      (select count(*) from qarar_governance.workflow_instance_steps s where s.workflow_instance_id=i.id and s.organization_id=o) steps_total,
      (select count(*) from qarar_governance.workflow_instance_steps s where s.workflow_instance_id=i.id and s.organization_id=o and s.status='completed') steps_done,
      coalesce(st.assigned_unit_id, t.current_unit_id) at_unit_id
    from qarar_topics.topics t
    left join qarar_topics.topic_categories cat on cat.id=t.category_id and cat.organization_id=t.organization_id
    left join qarar_governance.workflow_instances i on i.id=t.workflow_instance_id and i.organization_id=t.organization_id
    left join lateral (select s.* from qarar_governance.workflow_instance_steps s
      where s.workflow_instance_id=i.id and s.organization_id=o and s.status='active' order by s.sequence_no limit 1) st on true
    where t.organization_id=o
  ),
  scoped as (
    select b.*, (b.status in ('approved','rejected','closed') or b.instance_status='completed') finished
    from base b
    where b.at_unit_id=any(scope)
      or exists (select 1 from qarar_meetings.agenda_items ai join qarar_meetings.meetings m on m.id=ai.meeting_id and m.organization_id=ai.organization_id
        where ai.organization_id=o and ai.topic_id=b.id and m.governance_unit_id=any(scope))
      or exists (select 1 from qarar_decisions.decisions d where d.organization_id=o and d.topic_id=b.id and d.governance_unit_id=any(scope))
  ),
  rows as materialized (
    select s.*, g.name_ar at_council_name_ar, d.decision_no, d.outcome_kind, d.issued_at decided_at,
      (select count(*) from qarar_meetings.agenda_items ai join qarar_meetings.meetings m on m.id=ai.meeting_id and m.organization_id=ai.organization_id
        where ai.organization_id=o and ai.topic_id=s.id and m.status<>'cancelled') listed_count,
      (select count(*) from qarar_execution.action_items a where a.organization_id=o and a.topic_id=s.id and a.status<>'cancelled') tasks,
      (select count(*) from qarar_execution.action_items a where a.organization_id=o and a.topic_id=s.id and a.status in ('completed','closed')) tasks_done,
      exists (select 1 from qarar_governance.oversight_violations v where v.organization_id=o and v.status='open' and v.rule_code='topic_stalled' and v.subject_id=s.id) stalled
    from scoped s
    left join qarar_core.governance_units g on g.id=s.at_unit_id and g.organization_id=o
    left join lateral (select x.decision_no, coalesce(x.outcome_kind, 'unspecified') outcome_kind, coalesce(x.issued_at, x.created_at) issued_at
      from qarar_decisions.decisions x where x.organization_id=o and x.topic_id=s.id
        and x.decision_status in ('approved','sent_to_execution','under_follow_up','closed','rejected')
      order by coalesce(x.issued_at, x.created_at) desc limit 1) d on true
    where not s.finished or (s.created_at>=y::timestamptz and s.created_at<(y + interval '1 year'))
  ),
  shaped as (
    select r.*,
      case when r.finished then 'finished' when r.stalled then 'stalled' when r.status='returned' then 'returned' else 'in_progress' end state,
      case when r.finished then greatest((coalesce(r.completed_at, r.decided_at, r.updated_at) at time zone 'Asia/Riyadh')::date - (r.created_at at time zone 'Asia/Riyadh')::date, 0)
           else today - (r.created_at at time zone 'Asia/Riyadh')::date end age_days,
      case when r.finished then null else greatest(today - (coalesce(r.step_opened_at, r.updated_at) at time zone 'Asia/Riyadh')::date, 0) end waiting_days
    from rows r
  )
  select jsonb_build_object('academic_year_start', y,
    'summary', jsonb_build_object('total', count(*), 'in_progress', count(*) filter (where state='in_progress'),
      'stalled', count(*) filter (where state='stalled'), 'returned', count(*) filter (where state='returned'),
      'finished', count(*) filter (where state='finished'), 'ungoverned', count(*) filter (where governance_source<>'regulated'),
      'avg_days_to_finish', round(avg(age_days) filter (where state='finished'), 1),
      'avg_waiting_days', round(avg(waiting_days) filter (where state<>'finished'), 1)),
    'by_council', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name_ar', x.name, 'open', x.n, 'stalled', x.st, 'longest_wait', x.mx) order by x.st desc, x.n desc, x.name)
      from (select at_unit_id id, at_council_name_ar name, count(*) n, count(*) filter (where state='stalled') st, max(waiting_days) mx
        from shaped where state<>'finished' and at_unit_id is not null group by 1, 2) x), '[]'),
    'by_category', coalesce((select jsonb_agg(jsonb_build_object('name_ar', x.name, 'total', x.n, 'finished', x.fin, 'avg_days_to_finish', x.av) order by x.n desc, x.name)
      from (select coalesce(category_name_ar, 'بلا تصنيف') name, count(*) n, count(*) filter (where state='finished') fin,
        round(avg(age_days) filter (where state='finished'), 1) av from shaped group by 1) x), '[]'),
    'topics', coalesce((select jsonb_agg(z.item) from (select jsonb_build_object('id', s.id, 'topic_no', s.topic_no, 'title_ar', s.title_ar,
        'category_name_ar', s.category_name_ar, 'governance_source', s.governance_source, 'state', s.state, 'status', s.status,
        'at_council_id', case when s.finished then null else s.at_unit_id end,
        'at_council_name_ar', case when s.finished then null else s.at_council_name_ar end,
        'waiting_days', s.waiting_days, 'age_days', s.age_days, 'created_on', (s.created_at at time zone 'Asia/Riyadh')::date,
        'steps_total', s.steps_total, 'steps_done', case when s.instance_status='completed' then s.steps_total else s.steps_done end,
        'listed_count', s.listed_count, 'decision_no', s.decision_no, 'outcome_kind', s.outcome_kind,
        'tasks', s.tasks, 'tasks_done', s.tasks_done, 'link', '/admin/topics/'||s.id) item
      from shaped s order by array_position(array['stalled','returned','in_progress','finished'], s.state), s.waiting_days desc nulls last, s.created_at desc limit 500) z), '[]'),
    'generated_at', now())
  into result from shaped;
  return result;
end;
$$;

create or replace function qarar_governance.get_council_performance_v2(p_council_id uuid, p_academic_year date default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog
as $$
declare o uuid := qarar_iam.current_organization_id(); u uuid := auth.uid(); y date; summary jsonb;
begin
  if u is null or o is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول'; end if;
  if p_council_id is null or not exists (
    select 1 from qarar_iam.performance_council_scope_v2(o, u) c where c=p_council_id) then
    raise exception using errcode='42501', message='هذا المجلس خارج المجالس التي تقودها أو تتابعها';
  end if;
  y := qarar_governance.oversight_academic_year(o, p_academic_year);
  select r into summary from qarar_governance.oversight_council_rows_v2(o, array[p_council_id], y) r;
  if summary is null then raise exception using errcode='P0002', message='المجلس غير موجود'; end if;
  return jsonb_build_object('academic_year_start', y,
    'council', summary || qarar_iam.council_profile_v2(o, p_council_id),
    'sessions', coalesce((select jsonb_agg(jsonb_build_object('meeting_id', l.meeting_id, 'title_ar', l.title_ar, 'meeting_no', l.meeting_no,
        'sequence_no', l.sequence_no, 'planned_on', l.planned_on, 'due_on', l.due_on, 'scheduled_on', l.scheduled_on, 'held_on', l.held_on,
        'status', l.status, 'outcome', l.outcome, 'late_days', l.late_days, 'present', l.present, 'recorded', l.recorded,
        'minutes_approved_on', l.minutes_approved_on, 'decisions', l.decisions, 'link', '/admin/meetings/'||l.meeting_id)
        order by l.due_on, l.sequence_no)
      from qarar_governance.oversight_session_ledger_v2(o, array[p_council_id], y) l), '[]'),
    'violations', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'rule_code', v.rule_code, 'rule_name_ar', r.name_ar,
        'subject_label', v.subject_label, 'link', v.subject_link, 'due_since', v.due_since, 'escalation_level', v.escalation_level)
        order by v.escalation_level desc, v.due_since)
      from qarar_governance.oversight_violations v
      join qarar_governance.effective_oversight_rules(o) r on r.rule_code=v.rule_code
      where v.organization_id=o and v.council_id=p_council_id and v.status='open'), '[]'),
    'generated_at', now());
end;
$$;

create or replace function qarar_governance.get_my_people_follow_up_v2(p_academic_year date default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog
as $$
declare o uuid := qarar_iam.current_organization_id(); u uuid := auth.uid(); y date; scope uuid[]; held uuid[];
  today date := (now() at time zone 'Asia/Riyadh')::date; people jsonb;
begin
  if u is null or o is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول'; end if;
  y := qarar_governance.oversight_academic_year(o, p_academic_year);
  scope := coalesce(array(select qarar_iam.performance_council_scope_v2(o, u)), '{}');
  held := coalesce(array(select s.meeting_id from qarar_meetings.council_sessions_v2(o, scope, y) s where s.held_on is not null), '{}');
  with att_rows as (
    select a.user_id, s.council_id, sum(a.present)::integer present, sum(a.recorded)::integer recorded
    from qarar_attendance.member_meeting_attendance_v2(o, held) a
    join qarar_meetings.council_sessions_v2(o, scope, y) s on s.meeting_id=a.meeting_id
    group by 1, 2
  ),
  members as (select distinct on (x.user_id, x.council_id) x.* from qarar_iam.council_members_v2(o, scope) x
    order by x.user_id, x.council_id, array_position(array['council_chair','council_rapporteur','council_member'], x.role_code)),
  person as (
    select m.user_id, max(m.full_name_ar) full_name_ar,
      jsonb_agg(jsonb_build_object('id', m.council_id, 'name_ar', g.name_ar, 'role_code', m.role_code, 'role_name_ar', m.role_name_ar,
        'attendance', jsonb_build_object('present', coalesce(ar.present, 0), 'recorded', coalesce(ar.recorded, 0)))
        order by array_position(array['council_chair','council_rapporteur','council_member'], m.role_code), g.name_ar) councils
    from members m join qarar_core.governance_units g on g.id=m.council_id and g.organization_id=o
    left join att_rows ar on ar.user_id=m.user_id and ar.council_id=m.council_id
    group by m.user_id
  ),
  tasks as (
    select a.assigned_user_id user_id, count(*) total, count(*) filter (where a.status in ('completed','closed')) done,
      count(*) filter (where a.status not in ('completed','closed') and a.due_date is not null and a.due_date<today) overdue
    from qarar_execution.action_items a
    join qarar_decisions.decisions d on d.id=a.decision_id and d.organization_id=a.organization_id
    where a.organization_id=o and d.governance_unit_id=any(scope) and a.status<>'cancelled' and a.assigned_user_id is not null
      and (a.status not in ('completed','closed') or (a.created_at>=y::timestamptz and a.created_at<(y + interval '1 year')))
    group by 1
  ),
  submitted as (
    select t.submitted_by_user_id user_id, count(*) n from qarar_topics.topics t
    where t.organization_id=o and t.created_at>=y::timestamptz and t.created_at<(y + interval '1 year') group by 1
  ),
  shaped as (
    select p.user_id, p.full_name_ar, p.councils,
      coalesce(att.present, 0) present, coalesce(att.recorded, 0) recorded, coalesce(v.eligible, 0) eligible, coalesce(v.voted, 0) voted,
      coalesce(ap.total, 0) approvals, coalesce(ap.signed, 0) signed, coalesce(ap.pending, 0) pending,
      coalesce(t.total, 0) tasks, coalesce(t.done, 0) tasks_done, coalesce(t.overdue, 0) tasks_overdue, coalesce(sb.n, 0) submitted
    from person p
    left join (select user_id, sum(present)::integer present, sum(recorded)::integer recorded from att_rows group by 1) att on att.user_id=p.user_id
    left join qarar_voting.member_votes_v2(o, held) v on v.user_id=p.user_id
    left join qarar_minutes.member_approvals_v2(o, held) ap on ap.user_id=p.user_id
    left join tasks t on t.user_id=p.user_id
    left join submitted sb on sb.user_id=p.user_id
  ),
  stated as (
    select s.*, case
      when s.tasks_overdue>0 or s.pending>0 or (s.recorded>0 and s.present*4<s.recorded*3) or (s.eligible>0 and s.voted*4<s.eligible*3) then 'attention'
      when s.recorded=0 and s.eligible=0 and s.approvals=0 and s.tasks=0 then 'no_activity'
      else 'regular' end state
    from shaped s
  )
  select coalesce(jsonb_agg(jsonb_build_object('user_id', user_id, 'full_name_ar', full_name_ar, 'councils', councils, 'state', state,
      'attendance', jsonb_build_object('present', present, 'recorded', recorded),
      'votes', jsonb_build_object('eligible', eligible, 'voted', voted),
      'minutes', jsonb_build_object('total', approvals, 'signed', signed, 'pending', pending),
      'tasks', jsonb_build_object('total', tasks, 'done', tasks_done, 'overdue', tasks_overdue),
      'topics_submitted', submitted)
    order by array_position(array['attention','regular','no_activity'], state), full_name_ar), '[]')
  into people from stated;
  return jsonb_build_object('academic_year_start', y,
    'summary', jsonb_build_object('total', jsonb_array_length(people),
      'attention', (select count(*) from jsonb_array_elements(people) p where p->>'state'='attention'),
      'regular', (select count(*) from jsonb_array_elements(people) p where p->>'state'='regular'),
      'no_activity', (select count(*) from jsonb_array_elements(people) p where p->>'state'='no_activity'),
      'present', (select coalesce(sum((p->'attendance'->>'present')::int), 0) from jsonb_array_elements(people) p),
      'recorded', (select coalesce(sum((p->'attendance'->>'recorded')::int), 0) from jsonb_array_elements(people) p),
      'voted', (select coalesce(sum((p->'votes'->>'voted')::int), 0) from jsonb_array_elements(people) p),
      'eligible', (select coalesce(sum((p->'votes'->>'eligible')::int), 0) from jsonb_array_elements(people) p),
      'pending_signatures', (select coalesce(sum((p->'minutes'->>'pending')::int), 0) from jsonb_array_elements(people) p),
      'tasks', (select coalesce(sum((p->'tasks'->>'total')::int), 0) from jsonb_array_elements(people) p),
      'tasks_done', (select coalesce(sum((p->'tasks'->>'done')::int), 0) from jsonb_array_elements(people) p),
      'tasks_overdue', (select coalesce(sum((p->'tasks'->>'overdue')::int), 0) from jsonb_array_elements(people) p)),
    'councils', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name_ar', g.name_ar) order by g.name_ar)
      from qarar_core.governance_units g where g.organization_id=o and g.id=any(scope)), '[]'),
    'people', people, 'generated_at', now());
end;
$$;

create or replace function qarar_governance.get_council_activity_v2(p_council_id uuid, p_academic_year date default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog
as $$
declare o uuid := qarar_iam.current_organization_id(); u uuid := auth.uid(); y date; today date := (now() at time zone 'Asia/Riyadh')::date;
begin
  if u is null or o is null then raise exception using errcode='42501', message='يلزم تسجيل الدخول'; end if;
  if p_council_id is null or not exists (
    select 1 from qarar_iam.performance_council_scope_v2(o, u) c where c=p_council_id) then
    raise exception using errcode='42501', message='هذا المجلس خارج المجالس التي تقودها أو تتابعها';
  end if;
  y := qarar_governance.oversight_academic_year(o, p_academic_year);
  return (
    with dec as (
      select c.decision_id, c.council_id, c.meeting_id, c.issued_at, c.outcome_kind, c.decision_status,
        coalesce(cl.name_ar, c.type_name_ar) type_name_ar, dd.decision_no, dd.decision_text, dd.topic_id, m.title_ar meeting_title_ar
      from qarar_decisions.council_decisions_v2(o, array[p_council_id]) c
      join qarar_decisions.decisions dd on dd.id=c.decision_id and dd.organization_id=o
      left join qarar_meetings.meetings m on m.id=c.meeting_id and m.organization_id=o
      left join qarar_topics.topics tt on tt.id=dd.topic_id and tt.organization_id=o
      left join qarar_governance.topic_type_versions_v2 tv on tv.id=tt.topic_type_version_id and tv.organization_id=o
      left join qarar_governance.topic_classifications_v2 cl on cl.id=tv.classification_id and cl.organization_id=o
      where coalesce(m.academic_year_start=y, c.issued_at>=y::timestamptz and c.issued_at<(y + interval '1 year'))
    ),
    items as (
      select a.id, a.action_no, a.title_ar, a.status, a.due_date, a.completed_at, a.decision_id, d.decision_no, d.meeting_id,
        us.full_name_ar assignee_name_ar, g.name_ar assignee_unit_ar
      from qarar_execution.action_items a join dec d on d.decision_id=a.decision_id
      left join qarar_iam.users us on us.id=a.assigned_user_id and us.organization_id=o
      left join qarar_core.governance_units g on g.id=a.assigned_unit_id and g.organization_id=o
      where a.organization_id=o and a.status<>'cancelled'
    )
    select jsonb_build_object('academic_year_start', y,
      'topics', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'topic_no', t.topic_no, 'title_ar', t.title_ar,
          'governance_source', coalesce(t.governance_source, 'legacy'), 'agenda_status', ai.agenda_status,
          'meeting_id', m.id, 'meeting_title_ar', m.title_ar, 'meeting_date', m.scheduled_date,
          'decision_no', (select d.decision_no from dec d where d.topic_id=t.id and d.meeting_id=m.id order by d.issued_at desc limit 1),
          'outcome_kind', (select d.outcome_kind from dec d where d.topic_id=t.id and d.meeting_id=m.id order by d.issued_at desc limit 1),
          'link', '/admin/topics/'||t.id) order by m.scheduled_date desc, ai.agenda_order)
        from qarar_meetings.agenda_items ai
        join qarar_meetings.meetings m on m.id=ai.meeting_id and m.organization_id=ai.organization_id
        join qarar_topics.topics t on t.id=ai.topic_id and t.organization_id=ai.organization_id
        where ai.organization_id=o and m.governance_unit_id=p_council_id and m.academic_year_start=y and m.status<>'cancelled'), '[]'),
      'decisions', coalesce((select jsonb_agg(jsonb_build_object('id', d.decision_id, 'decision_no', d.decision_no, 'decision_text', d.decision_text,
          'outcome_kind', d.outcome_kind, 'type_name_ar', d.type_name_ar, 'issued_at', d.issued_at,
          'meeting_id', d.meeting_id, 'meeting_title_ar', d.meeting_title_ar,
          'topic_title_ar', (select t.title_ar from qarar_topics.topics t where t.id=d.topic_id and t.organization_id=o),
          'tasks', (select count(*) from items i where i.decision_id=d.decision_id),
          'tasks_done', (select count(*) from items i where i.decision_id=d.decision_id and i.status in ('completed','closed')),
          'link', case when d.meeting_id is not null then '/admin/meetings/'||d.meeting_id end) order by d.issued_at desc)
        from dec d), '[]'),
      'tasks', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'action_no', i.action_no, 'title_ar', i.title_ar, 'status', i.status,
          'due_date', i.due_date, 'overdue', i.status not in ('completed','closed') and i.due_date is not null and i.due_date<today,
          'assignee_name_ar', i.assignee_name_ar, 'assignee_unit_ar', i.assignee_unit_ar, 'decision_no', i.decision_no,
          'meeting_id', i.meeting_id, 'link', '/admin/tasks?task='||i.id) order by i.status in ('completed','closed'), i.due_date nulls last)
        from items i), '[]'))
  );
end;
$$;

notify pgrst, 'reload schema';
commit;
