-- Found in the devqarar run of 16 December 2026, before the production release:
-- 1. A topic's page did not open when the topic had no category or no current council: get_topic_detail joined both
--    with inner joins and returned nothing. Production holds three such topics (live topics of 12 December), and a
--    topic returned for correction has no current council. Both joins, and the submitter's, become outer joins.
-- 2. The return note and the decision ended the chair's reason with a second full stop, and set the topic number in
--    brackets that reverse around a Latin reference inside an Arabic line.
-- Impact map: docs/engineering/impact/TOPIC_REJECTION_RETURN_TO_ORIGIN_20261214_AR.md (section «تجربة 16 ديسمبر»).
begin;

CREATE OR REPLACE FUNCTION qarar_topics.get_topic_detail(p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_topic qarar_topics.topics%rowtype;
  v_result jsonb;
begin
  if v_org is null or auth.uid() is null then
    raise exception 'active authenticated account is required' using errcode = '42501';
  end if;
  select * into v_topic from qarar_topics.topics
  where id = p_topic_id and organization_id = v_org;
  if v_topic.id is null then
    raise exception 'topic not found' using errcode = 'P0002';
  end if;
  if v_topic.submitted_by_user_id <> auth.uid()
     and not qarar_iam.is_system_admin()
     and not qarar_iam.has_permission('topics.read', v_topic.current_unit_id)
     and not qarar_iam.has_permission('topics.review', v_topic.current_unit_id) then
    raise exception 'permission denied: topics.read' using errcode = '42501';
  end if;

  select to_jsonb(t)
    || jsonb_build_object(
      'category', jsonb_build_object('id', c.id, 'code', c.code, 'name_ar', c.name_ar, 'name_en', c.name_en),
      'governance_unit', jsonb_build_object('id', gu.id, 'code', gu.code, 'name_ar', gu.name_ar, 'name_en', gu.name_en),
      'submitted_by', jsonb_build_object('id', u.id, 'full_name_ar', u.full_name_ar, 'full_name_en', u.full_name_en),
      'history', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'id', h.id, 'from_status', h.from_status, 'to_status', h.to_status,
            'change_reason', h.change_reason, 'changed_at', h.changed_at,
            'changed_by_user_id', h.changed_by_user_id,
            'changed_by_name_ar', hu.full_name_ar
          ) order by h.changed_at, h.id
        )
        from qarar_topics.topic_status_history h
        left join qarar_iam.users hu on hu.id = h.changed_by_user_id
        where h.topic_id = t.id and h.organization_id = t.organization_id
      ), '[]'::jsonb),
      'allowed_review_actions', case
        when t.submitted_by_user_id = auth.uid()
          or (not qarar_iam.is_system_admin() and not qarar_iam.has_permission('topics.review', t.current_unit_id))
          then '[]'::jsonb
        when t.status = 'new' then '["start_review","approve","return","reject","defer"]'::jsonb
        when t.status = 'under_review' then '["approve","return","reject","defer"]'::jsonb
        when t.status = 'deferred' then '["resume"]'::jsonb
        else '[]'::jsonb
      end
    )
  into v_result
  from qarar_topics.topics t
  left join qarar_topics.topic_categories c on c.id = t.category_id
  left join qarar_core.governance_units gu on gu.id = t.current_unit_id
  left join qarar_iam.users u on u.id = t.submitted_by_user_id
  where t.id = v_topic.id;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION qarar_governance.return_topic_to_origin(p_topic_id uuid, p_reason text, p_idempotency_key uuid, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_org uuid := qarar_iam.current_organization_id(); v_actor uuid := auth.uid(); v_now timestamptz := clock_timestamp();
  v_topic qarar_topics.topics%rowtype; v_current qarar_governance.workflow_instance_steps%rowtype;
  v_from_name text; v_origin uuid; v_origin_name text; v_passed uuid[]; v_label text; v_note text; v_notes integer; v_id uuid;
begin
  if v_org is null or v_actor is null or coalesce(current_setting('qarar.rejected_vote_resolution', true), '') <> 'on' then
    raise exception using errcode='42501', message='تتم الإعادة للمجلس الأدنى بقرار رئيس المجلس بعد التصويت بالرفض.';
  end if;
  select * into v_topic from qarar_topics.topics where id = p_topic_id and organization_id = v_org for update;
  select * into v_current from qarar_governance.workflow_instance_steps
  where id = v_topic.current_workflow_step_id and organization_id = v_org and status = 'active' for update;
  if v_topic.id is null or v_current.id is null or v_current.action_version <> p_expected_version then
    raise exception using errcode='PT409', message='تغيرت مرحلة الموضوع؛ حدّث الصفحة.';
  end if;
  perform 1 from qarar_governance.workflow_instances where id = v_current.workflow_instance_id for update;
  select name_ar into v_from_name from qarar_core.governance_units where id = v_current.assigned_unit_id;
  select o.origin_unit_id, o.origin_unit_name_ar into v_origin, v_origin_name from qarar_governance.topic_origin_route(v_current.id) o;
  select coalesce(array_agg(x.unit order by x.seq desc), '{}') into v_passed
  from (select assigned_unit_id as unit, max(sequence_no) as seq from qarar_governance.workflow_instance_steps
        where workflow_instance_id = v_current.workflow_instance_id and sequence_no < v_current.sequence_no
          and status = 'completed' and assigned_unit_id is not null and assigned_unit_id <> v_current.assigned_unit_id
        group by assigned_unit_id) x;
  v_label := case when cardinality(v_passed) = 0 then 'مقدّم الموضوع' else coalesce(v_origin_name, 'المجلس الأول') end;

  -- Keep the history of each council before the steps change.
  insert into qarar_governance.workflow_step_cycles(organization_id, workflow_instance_id, workflow_instance_step_id, template_step_id,
    cycle_no, status, assigned_unit_id, opened_at, closed_at, acted_by_user_id, outcome_code, reason, action_idempotency_key, created_at)
  select s.organization_id, s.workflow_instance_id, s.id, s.template_step_id, 1, s.status, s.assigned_unit_id, s.opened_at, s.acted_at,
    s.acted_by_user_id, s.outcome_code, case when char_length(btrim(coalesce(s.comment, ''))) >= 10 then btrim(s.comment) end,
    s.action_idempotency_key, s.created_at
  from qarar_governance.workflow_instance_steps s where s.workflow_instance_id = v_current.workflow_instance_id
  on conflict (workflow_instance_id, template_step_id, cycle_no) do nothing;
  update qarar_governance.workflow_step_cycles
  set status = 'rejected', closed_at = v_now, acted_by_user_id = v_actor, outcome_code = 'rejected', reason = btrim(p_reason),
      action_idempotency_key = p_idempotency_key
  where workflow_instance_id = v_current.workflow_instance_id and template_step_id = v_current.template_step_id
    and cycle_no = (select max(cycle_no) from qarar_governance.workflow_step_cycles
                    where workflow_instance_id = v_current.workflow_instance_id and template_step_id = v_current.template_step_id);

  update qarar_governance.workflow_instance_steps
  set status = 'rejected', acted_by_user_id = v_actor, acted_at = v_now, outcome_code = 'rejected', comment = btrim(p_reason),
      action_idempotency_key = p_idempotency_key, action_version = action_version + 1, updated_at = v_now
  where id = v_current.id;
  update qarar_governance.workflow_instance_steps
  set status = 'returned', outcome_code = 'returned', comment = btrim(p_reason), action_version = action_version + 1, updated_at = v_now
  where workflow_instance_id = v_current.workflow_instance_id and sequence_no < v_current.sequence_no and status = 'completed';
  update qarar_governance.workflow_instance_steps set status = 'cancelled', action_version = action_version + 1, updated_at = v_now
  where workflow_instance_id = v_current.workflow_instance_id and sequence_no > v_current.sequence_no and status = 'pending';
  update qarar_governance.workflow_instances set current_step_id = null, status = 'rejected', completed_at = v_now, updated_at = v_now
  where id = v_current.workflow_instance_id;
  update qarar_topics.topics
  set status = 'rejected', routing_status = 'routing_blocked', current_workflow_step_id = null,
      current_unit_id = coalesce(v_origin, current_unit_id), updated_at = v_now
  where id = v_topic.id;

  -- The reason is the chair's sentence: its own closing stop is dropped so the note does not end it twice, and the topic
  -- number is not set in brackets, which reverse around a Latin reference in an Arabic line.
  v_note := format(E'\n\n**ملحوظة بعد الاعتماد:** أُعيد هذا الموضوع «%s»، رقمه %s، من %s بتاريخ %s، للسبب: %s. ويُقدَّم من جديد كموضوع جديد بعد استيفاء المتطلبات.',
    v_topic.title_ar, v_topic.topic_no, coalesce(v_from_name, 'المجلس الأعلى'), to_char(v_now at time zone 'Asia/Aden', 'YYYY/MM/DD'),
    rtrim(btrim(p_reason), '.。؛;,، '));
  v_notes := qarar_minutes.add_topic_return_notes(v_org, v_topic.id, v_passed, v_note,
    left(format('إضافة ملحوظة إعادة الموضوع «%s» من %s', v_topic.title_ar, coalesce(v_from_name, 'المجلس الأعلى')), 1000),
    p_idempotency_key, v_actor);
  insert into qarar_governance.topic_origin_returns(organization_id, topic_id, workflow_instance_id, returned_from_step_id,
    returned_from_unit_id, origin_unit_id, passed_unit_ids, reason, minutes_noted, returned_by_user_id, idempotency_key)
  values (v_org, v_topic.id, v_current.workflow_instance_id, v_current.id, v_current.assigned_unit_id,
    coalesce(v_origin, v_current.assigned_unit_id), v_passed, btrim(p_reason), v_notes, v_actor, p_idempotency_key)
  returning id into v_id;
  if v_topic.submitted_by_user_id is not null then
    perform qarar_governance.push_user_notification(v_org, v_topic.submitted_by_user_id, 'other', 'أُعيد موضوعك',
      format('أعاد %s الموضوع «%s»، للسبب: %s. عدّله وقدّمه من جديد كموضوع جديد.', coalesce(v_from_name, 'المجلس'), v_topic.title_ar, btrim(p_reason)),
      '/admin/topics/' || v_topic.id, 'topic', v_topic.id, 'topic-origin-return:' || v_topic.id);
  end if;
  perform qarar_audit.append_audit_log(v_org, 'topic.returned_to_origin', 'topics', v_topic.id,
    jsonb_build_object('reason', btrim(p_reason), 'from_step_id', v_current.id, 'from_unit_id', v_current.assigned_unit_id,
      'origin_unit_id', v_origin, 'passed_unit_ids', to_jsonb(v_passed), 'minutes_noted', v_notes, 'idempotency_key', p_idempotency_key));
  return jsonb_build_object('origin_return_id', v_id, 'origin_label_ar', v_label, 'minutes_noted', v_notes);
end $function$;

CREATE OR REPLACE FUNCTION qarar_voting.resolve_rejected_vote(p_voting_round_id uuid, p_resolution text, p_reason text, p_idempotency_key uuid, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_org uuid:=qarar_iam.current_organization_id(); v_actor uuid:=auth.uid();
  v_resolution qarar_voting.rejected_vote_resolutions%rowtype;
  v_round qarar_voting.voting_rounds%rowtype; v_meeting qarar_meetings.meetings%rowtype;
  v_topic_title text;
  v_destination text;
  v_decision_text text; v_decision_id uuid; v_outcome text;
begin
  if p_resolution = 'return_previous' then
    raise exception using errcode='22023',message='أصبحت الإعادة تنزل عبر المجالس السابقة حتى المجلس الأول؛ اختر «إعادته للمجلس الأدنى».';
  end if;
  if p_resolution is null or p_resolution not in ('final_reject','return_to_origin') then
    raise exception using errcode='22023',message='اختر إنهاء الموضوع بالرفض أو إعادته للمجلس الأدنى.';
  end if;
  if p_idempotency_key is null then raise exception using errcode='22023',message='تعذر تأكيد العملية؛ أعد المحاولة.'; end if;
  select * into v_resolution from qarar_voting.rejected_vote_resolutions
  where voting_round_id=p_voting_round_id and organization_id=v_org for update;
  if v_resolution.id is null then raise exception using errcode='P0002',message='لا يوجد قرار معلق لهذه الجولة.'; end if;
  if v_resolution.status='resolved' and v_resolution.idempotency_key=p_idempotency_key then
    return jsonb_build_object('resolution_id',v_resolution.id,'idempotent_replay',true);
  end if;
  if v_resolution.status<>'pending' or p_expected_version<>v_resolution.action_version then
    raise exception using errcode='PT409',message='حُسمت هذه النتيجة أو تغيرت؛ حدّث الغرفة.';
  end if;
  select * into v_round from qarar_voting.voting_rounds where id=p_voting_round_id and organization_id=v_org for update;
  select * into v_meeting from qarar_meetings.meetings where id=v_round.meeting_id and organization_id=v_org;
  if not qarar_iam.has_unit_role_code(v_meeting.governance_unit_id,array['council_chair']) then
    raise exception using errcode='42501',message='حسم نتيجة الرفض من اختصاص رئيس المجلس الحالي.';
  end if;
  if v_round.status<>'closed' or v_round.result<>'rejected' or v_round.workflow_instance_step_id<>v_resolution.workflow_instance_step_id then
    raise exception using errcode='55000',message='الجولة ليست نتيجة رفض مغلقة صالحة لهذه المرحلة.';
  end if;
  v_topic_title:=qarar_governance.current_active_topic_title(v_resolution.topic_id,v_resolution.workflow_instance_step_id,v_resolution.expected_step_version);
  if v_topic_title is null then
    raise exception using errcode='PT409',message='تغيرت مرحلة الموضوع منذ إغلاق التصويت؛ حدّث الغرفة.';
  end if;
  if p_resolution='return_to_origin' then
    if char_length(btrim(coalesce(p_reason,'')))<10 then
      raise exception using errcode='22023',message='اكتب سبب الإعادة بوضوح في عشرة أحرف على الأقل.';
    end if;
    perform set_config('qarar.rejected_vote_resolution','on',true);
    v_destination:=qarar_governance.return_topic_to_origin(v_resolution.topic_id,btrim(p_reason),p_idempotency_key,v_resolution.expected_step_version)->>'origin_label_ar';
    v_outcome:='return';
    v_decision_text:=format('قرر المجلس عدم الموافقة على «%s» وإعادته إلى %s، للسبب: %s. ويُقدَّم من جديد كموضوع جديد بعد استيفاء المتطلبات.',v_topic_title,v_destination,rtrim(btrim(p_reason),'.。؛;,، '));
  else
    v_destination:=null;
    perform set_config('qarar.voting_transition','on',true);
    perform set_config('qarar.voting_round_id',v_round.id::text,true);
    perform qarar_governance.act_topic_workflow_step(v_resolution.topic_id,'rejected','حسم الرئيس نتيجة التصويت بالرفض',p_idempotency_key,v_resolution.expected_step_version);
    v_outcome:='rejection';
    v_decision_text:=format('قرر المجلس عدم الموافقة على «%s» وإنهاء مساره.',v_topic_title);
  end if;
  v_decision_id:=qarar_decisions.record_rejected_vote_resolution_decision(v_round.id,v_outcome,v_decision_text);
  update qarar_voting.rejected_vote_resolutions set status='resolved',resolution=p_resolution,
    reason=case when p_resolution='return_to_origin' then btrim(p_reason) end,
    resolved_by_user_id=v_actor,resolved_at=clock_timestamp(),idempotency_key=p_idempotency_key,
    action_version=action_version+1,updated_at=clock_timestamp()
  where id=v_resolution.id;
  perform qarar_audit.append_audit_log(v_org,'voting.rejection_resolved','voting_rounds',v_round.id,
    jsonb_build_object('resolution',p_resolution,'reason',case when p_resolution='return_to_origin' then btrim(p_reason) end,
      'decision_id',v_decision_id,'destination',v_destination,'idempotency_key',p_idempotency_key));
  return jsonb_build_object('resolution_id',v_resolution.id,'decision_id',v_decision_id,
    'resolution',p_resolution,'idempotent_replay',false);
end;
$function$;

notify pgrst,'reload schema';
commit;
