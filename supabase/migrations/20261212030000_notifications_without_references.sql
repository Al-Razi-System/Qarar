-- 12 December 2026: notifications name things by their titles, never by reference numbers (owner's request).
-- The oversight subject is the task or topic title alone; the WhatsApp templates in services/notification-worker
-- drop the meeting, decision and task numbers in the same batch. Open violations already detected are relabelled.
-- Impact map: docs/engineering/impact/NOTIFICATIONS_AND_UNANIMITY_20261212_AR.md
begin;

CREATE OR REPLACE FUNCTION qarar_governance.oversight_candidates(p_org uuid, p_as_of timestamp with time zone)
 RETURNS TABLE(rule_code text, council_id uuid, subject_type text, subject_id uuid, subject_label text, subject_link text, due_since timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  with rules as (select * from qarar_governance.effective_oversight_rules(p_org) where enabled)
  select 'meeting_cycle_missed', m.governance_unit_id, 'meeting', m.id, m.title_ar, '/admin/meetings/'||m.id,
    (m.planned_window_end + 1)::timestamptz + make_interval(days => r.threshold_days)
  from qarar_meetings.meetings m join rules r on r.rule_code='meeting_cycle_missed'
  where m.organization_id=p_org and m.status='draft' and not m.schedule_date_confirmed and m.planned_window_end is not null
    and (m.planned_window_end + 1)::timestamptz + make_interval(days => r.threshold_days) <= p_as_of
  union all
  select 'task_overdue', d.governance_unit_id, 'action_item', a.id, a.title_ar, '/admin/tasks?task='||a.id,
    (a.due_date + 1)::timestamptz + make_interval(days => r.threshold_days)
  from qarar_execution.action_items a join rules r on r.rule_code='task_overdue'
  join qarar_decisions.decisions d on d.id=a.decision_id and d.organization_id=a.organization_id
  where a.organization_id=p_org and a.status not in ('completed','cancelled') and a.due_date is not null
    and (a.due_date + 1)::timestamptz + make_interval(days => r.threshold_days) <= p_as_of
  union all
  select 'minutes_pending', m.governance_unit_id, 'meeting', m.id, m.title_ar, '/admin/meetings/'||m.id,
    coalesce(h.entered_at, m.updated_at) + make_interval(days => r.threshold_days)
  from qarar_meetings.meetings m join rules r on r.rule_code='minutes_pending'
  left join lateral (
    select coalesce(max(x.changed_at) filter (where x.to_status='waiting_for_minutes'), max(x.changed_at)) entered_at
    from qarar_meetings.meeting_status_history x
    where x.meeting_id=m.id and x.organization_id=m.organization_id and x.to_status in ('waiting_for_minutes','waiting_for_approval')
  ) h on true
  where m.organization_id=p_org and m.status in ('waiting_for_minutes','waiting_for_approval')
    and coalesce(h.entered_at, m.updated_at) + make_interval(days => r.threshold_days) <= p_as_of
  union all
  select 'topic_stalled', s.assigned_unit_id, 'topic', t.id, t.title_ar, '/admin/topics/'||t.id,
    s.opened_at + make_interval(days => r.threshold_days)
  from qarar_governance.workflow_instance_steps s join rules r on r.rule_code='topic_stalled'
  join qarar_governance.workflow_instances i on i.id=s.workflow_instance_id and i.organization_id=s.organization_id
  join qarar_topics.topics t on t.id=i.topic_id and t.organization_id=i.organization_id
  join qarar_core.governance_units g on g.id=s.assigned_unit_id and g.organization_id=s.organization_id
  join qarar_core.governance_unit_types gt on gt.id=g.unit_type_id and gt.is_council_type
  where s.organization_id=p_org and s.status='active' and s.opened_at is not null
    and s.opened_at + make_interval(days => r.threshold_days) <= p_as_of
  union all
  select 'quorum_continuation', m.governance_unit_id, 'meeting', m.id, m.title_ar, '/admin/meetings/'||m.id,
    coalesce((m.quorum_continuation->>'authorized_at')::timestamptz, m.updated_at)
  from qarar_meetings.meetings m join rules r on r.rule_code='quorum_continuation'
  where m.organization_id=p_org and m.quorum_continuation is not null and m.status not in ('closed','archived','cancelled')
$function$;

-- Open violations keep the label they were detected with; drop the leading reference from those still open.
update qarar_governance.oversight_violations
set subject_label = regexp_replace(subject_label, '^[A-Z]{1,4}-[0-9]{4}-[0-9]{6} ', '')
where status = 'open' and subject_type in ('action_item','topic') and subject_label ~ '^[A-Z]{1,4}-[0-9]{4}-[0-9]{6} ';

notify pgrst, 'reload schema';
commit;
