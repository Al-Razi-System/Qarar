-- Evaluate meeting eligibility at the meeting date even after an effective membership ends.
-- Impact map: docs/engineering/impact/HISTORICAL_MEETING_MEMBERSHIP_READINESS_AR.md
begin;

create or replace function qarar_meetings.get_meeting_readiness(p_meeting_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_agenda integer;
  v_members integer;
  v_chair integer;
  v_rapporteur integer;
begin
  select * into v_m
  from qarar_meetings.meetings
  where id=p_meeting_id and organization_id=qarar_iam.current_organization_id();
  if v_m.id is null then
    raise exception using errcode='P0002',message='الاجتماع غير موجود';
  end if;
  if not qarar_iam.is_system_admin()
     and not qarar_iam.has_permission('meetings.read',v_m.governance_unit_id)
     and not qarar_iam.has_permission('meetings.manage',v_m.governance_unit_id) then
    raise exception using errcode='42501',message='غير مصرح بعرض جاهزية الاجتماع';
  end if;

  select count(*) into v_agenda
  from qarar_meetings.agenda_items
  where meeting_id=v_m.id;

  select count(*),
         count(*) filter(where r.code='council_chair'),
         count(*) filter(where r.code='council_rapporteur')
    into v_members,v_chair,v_rapporteur
  from qarar_iam.memberships ms
  join qarar_iam.roles r on r.id=ms.role_id and r.organization_id=ms.organization_id
  where ms.organization_id=v_m.organization_id
    and ms.governance_unit_id=v_m.governance_unit_id
    and ms.membership_status in ('active','ended')
    and ms.start_date<=v_m.scheduled_date
    and (ms.end_date is null or ms.end_date>=v_m.scheduled_date);

  return jsonb_build_object(
    'ready',v_agenda>0 and v_members>0 and v_chair>0 and v_rapporteur>0,
    'checks',jsonb_build_array(
      jsonb_build_object('code','agenda','label','يوجد بند واحد على الأقل','complete',v_agenda>0,'count',v_agenda),
      jsonb_build_object('code','members','label','يوجد أعضاء فعّالون في تاريخ الاجتماع','complete',v_members>0,'count',v_members),
      jsonb_build_object('code','chair','label','رئيس المجلس فعّال في تاريخ الاجتماع','complete',v_chair>0),
      jsonb_build_object('code','rapporteur','label','مقرر المجلس فعّال في تاريخ الاجتماع','complete',v_rapporteur>0)
    )
  );
end $$;

create or replace function qarar_meetings.send_meeting_invitations(
  p_meeting_id uuid,
  p_expected_updated_at timestamptz
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  v_m qarar_meetings.meetings%rowtype;
  v_count integer;
  v_snapshot jsonb;
begin
  select * into v_m
  from qarar_meetings.meetings
  where id=p_meeting_id and organization_id=qarar_iam.current_organization_id()
  for update;
  if v_m.id is null then
    raise exception using errcode='P0002',message='الاجتماع غير موجود';
  end if;
  perform qarar_iam.assert_permission('meetings.manage',v_m.governance_unit_id);
  if v_m.status<>'scheduled' then
    raise exception using errcode='23514',message='تُرسل الدعوات للاجتماع المجدول فقط';
  end if;
  if p_expected_updated_at is null or p_expected_updated_at<>v_m.updated_at then
    raise exception using errcode='40001',message='تم تحديث الاجتماع؛ أعد تحميله';
  end if;
  if not exists(select 1 from qarar_meetings.agenda_items where meeting_id=v_m.id) then
    raise exception using errcode='23514',message='أضف بندًا واحدًا على الأقل قبل إرسال الدعوات';
  end if;
  if v_m.start_time is null or v_m.end_time is null or v_m.end_time<=v_m.start_time then
    raise exception using errcode='22023',message='حدد وقت بداية الاجتماع ونهايته قبل تجهيز الدعوات';
  end if;

  v_snapshot:=qarar_meetings.meeting_invitation_snapshot(v_m.id);
  with recipients as (
    select distinct ms.user_id
    from qarar_iam.memberships ms
    where ms.organization_id=v_m.organization_id
      and ms.governance_unit_id=v_m.governance_unit_id
      and ms.membership_status in ('active','ended')
      and ms.start_date<=v_m.scheduled_date
      and (ms.end_date is null or ms.end_date>=v_m.scheduled_date)
  ), inserted as (
    insert into qarar_governance.notification_outbox(
      organization_id,aggregate_type,aggregate_id,event_type,payload,deduplication_key
    )
    select v_m.organization_id,'meeting',v_m.id,'meeting.invitation.requested',
           v_snapshot||jsonb_build_object('recipient_user_id',r.user_id,'recipient_role','member'),
           'meeting-invitation:'||v_m.id||':'||r.user_id
    from recipients r
    on conflict(organization_id,deduplication_key) do nothing
    returning 1
  )
  select count(*) into v_count from inserted;

  perform qarar_audit.append_audit_log(
    v_m.organization_id,'meetings.invitations.request','meetings',v_m.id,
    jsonb_build_object('queued',v_count,'invitation_version',v_snapshot->'invitation_version')
  );
  return jsonb_build_object('meeting_id',v_m.id,'queued',v_count,'status','queued');
end $$;

create or replace function qarar_meetings.enforce_ready_meeting_integrity()
returns trigger language plpgsql security definer set search_path=pg_catalog,qarar_meetings as $$
declare
  v_agenda integer;
  v_members integer;
  v_chair integer;
  v_rapporteur integer;
begin
  if new.status='ready_to_start' and old.status is distinct from new.status then
    select count(*) into v_agenda
    from qarar_meetings.agenda_items
    where meeting_id=new.id;

    select count(*),
           count(*) filter(where r.code='council_chair'),
           count(*) filter(where r.code='council_rapporteur')
      into v_members,v_chair,v_rapporteur
    from qarar_iam.memberships ms
    join qarar_iam.roles r on r.id=ms.role_id and r.organization_id=ms.organization_id
    where ms.organization_id=new.organization_id
      and ms.governance_unit_id=new.governance_unit_id
      and ms.membership_status in ('active','ended')
      and ms.start_date<=new.scheduled_date
      and (ms.end_date is null or ms.end_date>=new.scheduled_date);

    if v_agenda=0 or v_members=0 or v_chair=0 or v_rapporteur=0 then
      raise exception using errcode='23514',
        message='لا يمكن تجهيز الاجتماع قبل اكتمال جدول الأعمال والأعضاء والرئيس والمقرر في تاريخ الاجتماع';
    end if;
  end if;
  return new;
end $$;

notify pgrst,'reload schema';
commit;
