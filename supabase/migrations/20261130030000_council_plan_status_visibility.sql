-- The councils tree and the council's meetings tab read the same plan with two rules: the tree counted
-- only an active plan, the tab showed any plan without its state. A draft plan (generates no meetings)
-- therefore read as "no plan" in one place and as a working plan in the other. Both reads now carry the
-- plan's state; has_plan keeps its meaning (an active plan). Read-only; no data repair.
-- Impact map: docs/engineering/impact/COUNCIL_PLAN_STATUS_VISIBILITY_AR.md
begin;

create or replace function qarar_meetings.get_council_overview_v2()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog
as $$
declare v_org uuid:=qarar_iam.current_organization_id();
begin
  perform qarar_iam.assert_permission('governance.units.read',null);
  return coalesce((
    select jsonb_object_agg(u.id,jsonb_build_object(
      'chair_name_ar',(select usr.full_name_ar from qarar_iam.memberships m
        join qarar_iam.roles r on r.id=m.role_id and r.organization_id=m.organization_id and r.code='council_chair'
        join qarar_iam.users usr on usr.id=m.user_id
        where m.governance_unit_id=u.id and m.organization_id=v_org and m.membership_status='active'
          and m.start_date<=current_date and (m.end_date is null or m.end_date>=current_date)
        order by m.start_date desc limit 1),
      'member_count',(select count(distinct m.user_id)::integer from qarar_iam.memberships m
        where m.governance_unit_id=u.id and m.organization_id=v_org and m.membership_status='active'
          and m.start_date<=current_date and (m.end_date is null or m.end_date>=current_date)),
      'has_plan',exists(select 1 from qarar_meetings.council_meeting_plans_v2 p
        where p.governance_unit_id=u.id and p.organization_id=v_org and p.status='active'),
      'plan_status',(select p.status from qarar_meetings.council_meeting_plans_v2 p
        where p.governance_unit_id=u.id and p.organization_id=v_org),
      'meetings_total',(select count(*)::integer from qarar_meetings.meetings mt
        where mt.governance_unit_id=u.id and mt.organization_id=v_org),
      'next_meeting',(select jsonb_build_object('id',mt.id,'meeting_no',mt.meeting_no,'status',mt.status,
          'date',coalesce(mt.scheduled_date,mt.planned_window_start),'date_confirmed',mt.schedule_date_confirmed)
        from qarar_meetings.meetings mt
        where mt.governance_unit_id=u.id and mt.organization_id=v_org
          and mt.status in('in_progress','ready_to_start','scheduled','draft')
          and coalesce(mt.planned_window_end,mt.scheduled_date)>=current_date - 7
        order by (mt.status='in_progress') desc,coalesce(mt.scheduled_date,mt.planned_window_start),mt.created_at limit 1)
    ))
    from qarar_core.governance_units u
    join qarar_core.governance_unit_types t on t.id=u.unit_type_id and t.organization_id=u.organization_id and t.is_council_type
    where u.organization_id=v_org and u.status<>'archived'
  ),'{}'::jsonb);
end;
$$;

create or replace function qarar_core.admin_get_council_detail_v2(p_council_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog
as $$
declare o uuid:=qarar_iam.current_organization_id(); r jsonb;
begin
 r:=qarar_core.admin_get_council_detail(p_council_id);
 return r || jsonb_build_object('can_create_meeting_plan',qarar_iam.has_permission('governance.units.manage',null),'meeting_plan',(
  select jsonb_build_object('id',p.id,'status',p.status,'recurrence',p.recurrence,'monthly_week',p.monthly_week,'quorum_percentage',p.quorum_percentage,'first_meeting_date',p.first_meeting_date,
   'ends_on',p.ends_on,'meeting_type_name_ar',t.name_ar)
  from qarar_meetings.council_meeting_plans_v2 p
  join qarar_meetings.meeting_types t on t.id=p.meeting_type_id and t.organization_id=p.organization_id
  where p.organization_id=o and p.governance_unit_id=p_council_id));
end $$;

notify pgrst,'reload schema';
commit;
