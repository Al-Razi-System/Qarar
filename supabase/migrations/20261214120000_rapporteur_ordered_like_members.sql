-- Product owner, 2026-12-14: only the chair is fixed at the top of the minutes; the rapporteur is ordered like every other
-- member (by the meeting's own order, then the council order, then the name). Forward-only follow-up of 20261214010000/020000.
-- Approved minutes keep their frozen text. Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
begin;

create or replace function qarar_minutes.attendee_sort_key(p_user uuid, p_meeting uuid)
returns integer language sql stable security definer set search_path = pg_catalog as $$
  select case when mo.is_chair then 1 else 1000 + case when m.attendee_order_override is not null
      then coalesce(nullif(array_position(m.attendee_order_override, p_user), 0), 100000) else coalesce(mo.display_order, 100000) end end
  from qarar_meetings.meetings m
  cross join lateral (select coalesce(bool_or(rr.code = 'council_chair'), false) is_chair, min(ms.display_order) display_order
    from qarar_iam.memberships ms join qarar_iam.roles rr on rr.id = ms.role_id
    where ms.organization_id = m.organization_id and ms.governance_unit_id = m.governance_unit_id and ms.user_id = p_user and ms.membership_status = 'active') mo
  where m.id = p_meeting
$$;

create or replace function qarar_iam.get_member_display_order_v2(p_unit_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog as $$
declare o uuid := qarar_iam.current_organization_id();
begin
  if auth.uid() is null or not (qarar_iam.has_unit_role_code(p_unit_id, array['council_chair', 'council_rapporteur'])
      or qarar_iam.has_permission('governance.memberships.manage', p_unit_id)) then
    raise exception using errcode = '42501', message = 'ترتيب الأعضاء من اختصاص رئيس المجلس ومقرره ومدير المجلس.'; end if;
  -- is_leadership keeps its name for the existing client: it now marks the chair alone, the one fixed row.
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'full_name_ar', x.full_name_ar, 'role_name_ar', x.role_name_ar, 'is_leadership', x.is_chair)
      order by x.is_chair desc, x.display_order nulls last, x.full_name_ar)
    from (select ms.user_id, u.full_name_ar, bool_or(r.code = 'council_chair') is_chair,
        min(ms.display_order) display_order, (array_agg(r.name_ar order by case r.code when 'council_chair' then 1 when 'council_rapporteur' then 2 else 3 end))[1] role_name_ar
      from qarar_iam.memberships ms join qarar_iam.roles r on r.id = ms.role_id join qarar_iam.users u on u.id = ms.user_id
      where ms.organization_id = o and ms.governance_unit_id = p_unit_id and ms.membership_status = 'active'
      group by ms.user_id, u.full_name_ar) x), '[]'::jsonb);
end $$;

commit;
