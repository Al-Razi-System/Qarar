-- Production slowness, 21 December 2026: «المعاملات والموضوعات» spun for seconds. The dashboard log showed
-- search_topic_review_queue at 4–7 s per call and get_topic_prior_route_summaries at about 2 s.
-- Cause (measured on production as a council chair): both filter each topic with qarar_iam.has_permission(), and
-- has_permission() re-evaluates current_organization_id() — itself a users + auth.sessions lookup — for every row it
-- scans, plus is_system_admin() and the scoped-submission check. One call cost 15–400 ms, and the list made two or
-- three per topic for the page and again for its total, so the time grew with every topic submitted.
--
-- Same results, less work:
--   1. has_permission(): the actor and the organisation are read once per call (initplans) instead of per row.
--   2. search_topic_review_queue() and get_topic_prior_route_summaries(): permission is checked once per council
--      among the candidate topics, then topics are filtered by those councils — not once per topic.
-- Who may see what is unchanged; the checks are the same functions with the same arguments.
-- Verification (no automated timing test is reliable on shared CI): before/after timings recorded in the release
-- notes; functional coverage by tests 09, 90, 196 and the topic/prior-route suites.
begin;

create or replace function qarar_iam.has_permission(permission_code text, target_unit_id uuid default null::uuid)
returns boolean language sql stable security definer set search_path to 'pg_catalog' as $function$
  select coalesce(qarar_iam.is_system_admin(), false)
    or coalesce(exists(
      select 1
      from qarar_iam.memberships m
      join qarar_iam.roles r
        on r.id = m.role_id
       and r.organization_id = m.organization_id
       and r.is_active
      join qarar_iam.role_permissions rp
        on rp.role_id = r.id
       and rp.organization_id = m.organization_id
       and rp.is_active
      join qarar_iam.permissions p
        on p.id = rp.permission_id
       and p.organization_id = m.organization_id
       and p.is_active
      where m.organization_id = (select qarar_iam.current_organization_id())
        and m.membership_status = 'active'
        and m.start_date <= current_date
        and (m.end_date is null or m.end_date >= current_date)
        and p.code = permission_code
        and (
          m.user_id = (select auth.uid())
          or exists(
            select 1
            from qarar_iam.access_delegations d
            where d.source_membership_id = m.id
              and d.organization_id = m.organization_id
              and d.delegated_to_user_id = (select auth.uid())
              and d.status = 'active'
              and now() between d.starts_at and d.ends_at
          )
        )
        and (
          p.context_scope in ('system', 'organization', 'self')
          or (
            target_unit_id is not null
            and m.governance_unit_id = target_unit_id
          )
        )
    ), false) or (permission_code='topics.create' and qarar_iam.actor_can_submit_scoped_v2(auth.uid(),target_unit_id));
$function$;

do $$
declare d text; old_pred text; new_pred text;
begin
  -- 2a. The review queue: one permission check per council.
  d := pg_get_functiondef('qarar_topics.search_topic_review_queue(text,text,text,uuid,uuid,integer,integer)'::regprocedure);
  if position('v_units' in d) = 0 then
    old_pred := 'and (qarar_iam.is_system_admin()
               or qarar_iam.has_permission(''topics.read'', t.current_unit_id)
               or qarar_iam.has_permission(''topics.review'', t.current_unit_id))';
    if position(old_pred in d) = 0 then raise exception 'search_topic_review_queue changed (page predicate); review this migration'; end if;
    d := replace(d, old_pred, 'and t.current_unit_id = any(v_units)');
    old_pred := 'and (qarar_iam.is_system_admin()
             or qarar_iam.has_permission(''topics.read'', t.current_unit_id)
             or qarar_iam.has_permission(''topics.review'', t.current_unit_id))';
    if position(old_pred in d) = 0 then raise exception 'search_topic_review_queue changed (total predicate); review this migration'; end if;
    d := replace(d, old_pred, 'and t.current_unit_id = any(v_units)');
    if position('  v_offset integer := greatest(coalesce(p_offset, 0), 0);' in d) = 0 then raise exception 'search_topic_review_queue changed (declare); review this migration'; end if;
    d := replace(d, '  v_offset integer := greatest(coalesce(p_offset, 0), 0);',
      '  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_units uuid[];');
    if position('  return jsonb_build_object(
    ''items''' in d) = 0 then raise exception 'search_topic_review_queue changed (return); review this migration'; end if;
    d := replace(d, '  return jsonb_build_object(
    ''items''', '  -- The councils whose topics this user may read or review, each checked once.
  select coalesce(array_agg(c.unit_id), ''{}''::uuid[]) into v_units
  from (select distinct t.current_unit_id unit_id from qarar_topics.topics t
        where t.organization_id = v_org and t.current_unit_id is not null) c
  where qarar_iam.is_system_admin()
     or qarar_iam.has_permission(''topics.read'', c.unit_id)
     or qarar_iam.has_permission(''topics.review'', c.unit_id);

  return jsonb_build_object(
    ''items''');
    execute d;
  end if;

  -- 2b. Prior-route summaries: one permission check per council among the requested topics.
  d := pg_get_functiondef('qarar_governance.get_topic_prior_route_summaries(uuid[])'::regprocedure);
  if position('v_units' in d) = 0 then
    old_pred := '      and (
        t.submitted_by_user_id=v_user
        or qarar_iam.has_permission(''topics.read'',t.current_unit_id)
      )';
    if position(old_pred in d) = 0 then raise exception 'get_topic_prior_route_summaries changed; review this migration'; end if;
    d := replace(d, old_pred, '      and (
        t.submitted_by_user_id=v_user
        or t.current_unit_id=any(v_units)
      )');
    d := replace(d, '  v_user uuid:=auth.uid();
begin', '  v_user uuid:=auth.uid();
  v_units uuid[];
begin');
    d := replace(d, '  return coalesce((
    select jsonb_agg(jsonb_build_object(', '  select coalesce(array_agg(c.unit_id),''{}''::uuid[]) into v_units
  from (select distinct t.current_unit_id unit_id from qarar_topics.topics t
        where t.organization_id=v_org and t.id=any(coalesce(p_topic_ids,''{}''::uuid[])) and t.current_unit_id is not null) c
  where qarar_iam.has_permission(''topics.read'',c.unit_id);
  return coalesce((
    select jsonb_agg(jsonb_build_object(');
    if position('v_units uuid[];' in d) = 0 or position('into v_units' in d) = 0 then raise exception 'get_topic_prior_route_summaries changed (declare/return); review this migration'; end if;
    execute d;
  end if;
end $$;

notify pgrst, 'reload schema';
commit;
