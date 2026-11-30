-- Every agenda item the council settles carries a numbered decision the chair can see and build on during
-- the session. Until now only an approved vote got its decision in the room; a rejected vote got one only
-- when the session ended, and a discussion-only item never got one, so neither could take an assignment.
-- record_agenda_item_decision_v2 lets the chair or rapporteur write, in the session:
--   * the decision of a rejected vote (outcome_kind 'rejection'), unless the topic's route makes the chair
--     resolve the rejection first (that resolution writes its own decision);
--   * the decision of a discussed item that has no vote (new outcome_kind 'acknowledgement').
-- When the session ends, a discussion-only item still without a decision gets an acknowledgement decision,
-- as rejected, tied, postponed and referred items already do. A written decision of any kind waives the
-- item's summary for ending the session. Owner decision: 30 November 2026.
-- Impact map: docs/engineering/impact/ITEM_OUTCOME_DECISIONS_IN_SESSION_AR.md
begin;

alter table qarar_decisions.decisions drop constraint decisions_outcome_kind_check;
alter table qarar_decisions.decisions add constraint decisions_outcome_kind_check
  check (outcome_kind in ('approval','rejection','undecided','postponement','referral','return','acknowledgement'));

-- Whether the chair still has to resolve a rejected vote; owned by voting so decisions reads no voting table.
create function qarar_voting.rejected_vote_resolution_pending(p_voting_round_id uuid)
returns boolean language sql stable security definer set search_path=pg_catalog
as $$
  select exists(select 1 from qarar_voting.rejected_vote_resolutions
    where voting_round_id=p_voting_round_id and organization_id=qarar_iam.current_organization_id() and status='pending')
$$;
alter function qarar_voting.rejected_vote_resolution_pending(uuid) owner to qarar_voting_executor;
revoke all on function qarar_voting.rejected_vote_resolution_pending(uuid) from public,anon,authenticated,service_role;
grant usage on schema qarar_voting to qarar_decisions_executor;
grant execute on function qarar_voting.rejected_vote_resolution_pending(uuid) to qarar_decisions_executor;
insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'voting','qarar_voting',false
from pg_proc p where p.oid='qarar_voting.rejected_vote_resolution_pending(uuid)'::regprocedure
on conflict(function_oid) do nothing;
insert into qarar_architecture.module_function_execute_allowlist(source_module,target_schema,function_name,identity_arguments,rationale)
values('decisions','qarar_voting','rejected_vote_resolution_pending','p_voting_round_id uuid','Refuse an in-session rejection decision while the chair still has to resolve the rejected vote')
on conflict do nothing;

create function qarar_decisions.record_agenda_item_decision(p_agenda_item_id uuid, p_decision_text text)
returns jsonb language plpgsql security definer set search_path=pg_catalog
as $$
declare
  v_org uuid := qarar_iam.current_organization_id();
  v_item qarar_meetings.agenda_items%rowtype;
  v_meeting qarar_meetings.meetings%rowtype;
  v_round qarar_voting.voting_rounds%rowtype;
  v_kind text;
  v_no text;
  v_id uuid;
  v_existing jsonb;
begin
  if char_length(btrim(coalesce(p_decision_text, ''))) < 10 then
    raise exception using errcode='22023', message='يجب ألا يقل نص القرار عن 10 أحرف.';
  end if;
  select * into v_item from qarar_meetings.agenda_items where id=p_agenda_item_id and organization_id=v_org for update;
  if v_item.id is null then raise exception using errcode='P0002', message='بند جدول الأعمال غير موجود.'; end if;
  select * into v_meeting from qarar_meetings.meetings where id=v_item.meeting_id and organization_id=v_org;
  if v_meeting.status <> 'in_progress' then
    raise exception using errcode='55000', message='يُصاغ قرار البند أثناء انعقاد الجلسة فقط.';
  end if;
  if not (qarar_attendance.can_manage_live_meeting(v_meeting.id)
          or qarar_iam.has_permission('agenda.manage', v_meeting.governance_unit_id)
          or qarar_iam.has_unit_role_code(v_meeting.governance_unit_id, array['council_rapporteur'])) then
    raise exception using errcode='42501', message='صياغة القرار من اختصاص مقرر المجلس أو رئيسه.';
  end if;

  select jsonb_build_object('id',id,'decision_no',decision_no,'decision_status',decision_status,'outcome_kind',outcome_kind)
  into v_existing from qarar_decisions.decisions where organization_id=v_org and agenda_item_id=v_item.id;
  if v_existing is not null then return v_existing || jsonb_build_object('already_exists', true); end if;

  if exists(select 1 from qarar_voting.voting_rounds where agenda_item_id=v_item.id and organization_id=v_org and status='open') then
    raise exception using errcode='55000', message='أغلق جولة التصويت المفتوحة أولاً.';
  end if;
  select * into v_round from qarar_voting.voting_rounds
  where agenda_item_id=v_item.id and organization_id=v_org and status='closed'
  order by closed_at desc nulls last, round_number desc limit 1;

  if v_round.id is not null then
    if v_round.result = 'approved' then
      raise exception using errcode='55000', message='قرار الموافقة يُصاغ من «صياغة القرار المعتمد».';
    elsif v_round.result <> 'rejected' then
      raise exception using errcode='55000', message='لم يحسم التصويت هذا البند؛ يُوثق عند إنهاء الجلسة أنه لم يُحسم.';
    end if;
    if qarar_voting.rejected_vote_resolution_pending(v_round.id) then
      raise exception using errcode='55000', message='يحدد رئيس المجلس أولاً أثر عدم الموافقة على المسار.';
    end if;
    v_kind := 'rejection';
  elsif not v_item.requires_voting and v_item.agenda_status = 'discussed' then
    v_kind := 'acknowledgement';
  else
    raise exception using errcode='55000', message='يُصاغ قرار البند بعد إنهاء مناقشته أو إغلاق تصويته.';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_org::text || ':decision', 0));
  select 'DEC-' || to_char(current_date, 'YYYY') || '-' || lpad((count(*) + 1)::text, 6, '0') into v_no
  from qarar_decisions.decisions where organization_id=v_org and extract(year from created_at)=extract(year from current_date);
  insert into qarar_decisions.decisions(
    organization_id, decision_no, topic_id, meeting_id, agenda_item_id, governance_unit_id,
    decision_text, decision_status, issued_by_user_id, requires_approval, outcome_kind
  ) values (
    v_org, v_no, v_item.topic_id, v_meeting.id, v_item.id, v_meeting.governance_unit_id,
    btrim(p_decision_text), 'ready_for_approval', auth.uid(), true, v_kind
  ) returning id into v_id;
  perform qarar_audit.append_audit_log(v_org, 'decisions.create_for_item_outcome', 'decisions', v_id,
    jsonb_build_object('meeting_id', v_meeting.id, 'agenda_item_id', v_item.id, 'outcome_kind', v_kind,
      'voting_round_id', v_round.id));
  return jsonb_build_object('id', v_id, 'decision_no', v_no, 'decision_status', 'ready_for_approval',
    'outcome_kind', v_kind, 'already_exists', false);
end;
$$;

create function api_v2.record_agenda_item_decision_v2(p_agenda_item_id uuid, p_decision_text text)
returns jsonb language sql security definer set search_path=pg_catalog
as $$select qarar_decisions.record_agenda_item_decision(p_agenda_item_id, p_decision_text)$$;

alter function qarar_decisions.record_agenda_item_decision(uuid,text) owner to qarar_decisions_executor;
alter function api_v2.record_agenda_item_decision_v2(uuid,text) owner to qarar_api_executor;
revoke all on function qarar_decisions.record_agenda_item_decision(uuid,text) from public,anon,authenticated,service_role;
grant execute on function qarar_decisions.record_agenda_item_decision(uuid,text) to qarar_api_executor;
revoke all on function api_v2.record_agenda_item_decision_v2(uuid,text) from public,anon,service_role;
grant execute on function api_v2.record_agenda_item_decision_v2(uuid,text) to authenticated;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'decisions','qarar_decisions',false
from pg_proc p where p.oid='qarar_decisions.record_agenda_item_decision(uuid,text)'::regprocedure
on conflict(function_oid) do update set function_name=excluded.function_name,identity_arguments=excluded.identity_arguments,
  module_code=excluded.module_code,owning_schema=excluded.owning_schema,is_rls_predicate=false;
insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values('v2','record_agenda_item_decision_v2','qarar_decisions','record_agenda_item_decision','p_agenda_item_id uuid, p_decision_text text','decisions','authenticated')
on conflict(api_version,contract_name,identity_arguments) do update set implementation_schema=excluded.implementation_schema,
  implementation_name=excluded.implementation_name,module_code=excluded.module_code,audience=excluded.audience;

create or replace function qarar_meetings.record_outcome_decisions_on_session_end()
returns trigger language plpgsql security definer set search_path=pg_catalog
as $$
declare
  v_outcomes jsonb;
begin
  if new.status <> 'waiting_for_minutes' or old.status <> 'in_progress' then
    return null;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'agenda_item_id', o.id, 'topic_id', o.topic_id, 'outcome_kind', o.kind, 'decision_text', o.text
  ) order by o.agenda_order), '[]'::jsonb)
  into v_outcomes
  from (
    select ai.id, ai.topic_id, ai.agenda_order,
      case
        when r.agenda_item_id is not null then 'referral'
        when ai.agenda_status = 'postponed' then 'postponement'
        when vr.result = 'rejected' then 'rejection'
        when vr.result in ('tied', 'no_votes') then 'undecided'
        when vr.result is null and not ai.requires_voting and ai.agenda_status = 'discussed' then 'acknowledgement'
      end as kind,
      case
        when r.agenda_item_id is not null then
          format('قرر المجلس إحالة «%s» إلى %s، للسبب: %s', t.title_ar, u.name_ar, r.reason)
        when ai.agenda_status = 'postponed' then
          format('قرر المجلس تأجيل «%s»، للسبب: %s', t.title_ar, coalesce(nullif(btrim(ai.discussion_notes), ''), 'لم يُذكر سبب.'))
        when vr.result = 'rejected' then
          format('قرر المجلس عدم الموافقة على «%s».', t.title_ar)
        when vr.result in ('tied', 'no_votes') then
          format('لم يحسم المجلس «%s»، ويبقى الموضوع في مرحلته من مساره.', t.title_ar)
        when vr.result is null and not ai.requires_voting and ai.agenda_status = 'discussed' then
          format('أحيط المجلس علماً بـ«%s».', t.title_ar)
      end as text
    from qarar_meetings.agenda_items ai
    join qarar_topics.topics t on t.id = ai.topic_id and t.organization_id = ai.organization_id
    left join qarar_meetings.agenda_item_referrals r on r.agenda_item_id = ai.id and r.organization_id = ai.organization_id
    left join qarar_core.governance_units u on u.id = r.to_unit_id and u.organization_id = r.organization_id
    left join lateral (
      select round.result from qarar_voting.voting_rounds round
      where round.agenda_item_id = ai.id and round.organization_id = ai.organization_id and round.status = 'closed'
      order by round.closed_at desc nulls last, round.round_number desc
      limit 1
    ) vr on true
    where ai.meeting_id = new.id and ai.organization_id = new.organization_id
      and not exists (
        select 1 from qarar_decisions.decisions d
        where d.organization_id = ai.organization_id and d.agenda_item_id = ai.id
      )
  ) o
  where o.kind is not null;
  perform qarar_decisions.record_meeting_outcome_decisions(new.id, v_outcomes);
  return null;
end;
$$;

-- Any written decision of the item (approval, rejection, acknowledgement, a resolved rejection) documents
-- its outcome, so its summary is no longer required to end the session, as the room already shows
-- (owner decision of 9 November 2026, until now enforced on the server for approvals only).
create or replace function qarar_meetings.require_final_agenda_summaries()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_item record;
begin
  if new.status = 'waiting_for_minutes' and old.status is distinct from new.status then
    select ai.agenda_order, t.title_ar into v_item
    from qarar_meetings.agenda_items ai
    join qarar_topics.topics t on t.id = ai.topic_id
    left join lateral (
      select vr.closed_at
      from qarar_voting.voting_rounds vr
      where vr.agenda_item_id = ai.id and vr.status = 'closed'
      order by vr.closed_at desc nulls last, vr.opened_at desc
      limit 1
    ) closed_round on true
    where ai.meeting_id = new.id
      and ai.agenda_status in ('discussed','postponed')
      and (closed_round.closed_at is not null or ai.agenda_status = 'postponed' or t.meeting_scope_id is not null)
      and not exists(select 1 from qarar_decisions.decisions d
        where d.agenda_item_id = ai.id and d.organization_id = ai.organization_id)
      and not exists(select 1 from qarar_meetings.agenda_item_referrals r where r.agenda_item_id = ai.id)
      and (
        char_length(btrim(coalesce(ai.discussion_notes, ''))) < 5
        or (closed_round.closed_at is not null and ai.updated_at < closed_round.closed_at)
      )
    order by ai.agenda_order
    limit 1;

    if v_item.agenda_order is not null then
      raise exception 'احفظ ملخص النتائج والتوصيات النهائي للبند % «%» (البند بلا قرار مكتوب يوثق نتيجته).', v_item.agenda_order, v_item.title_ar
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$function$;

notify pgrst,'reload schema';
commit;
