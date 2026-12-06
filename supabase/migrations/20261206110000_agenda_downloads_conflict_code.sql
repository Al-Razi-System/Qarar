-- A stale download-policy revision is a business conflict: it answers PT409, never the retryable 40001
-- (migration 20261112070000 predates the rule enforced by test 169).
begin;

CREATE OR REPLACE FUNCTION qarar_meetings.set_agenda_item_downloads(p_agenda_item_id uuid, p_allowed boolean, p_expected_revision integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
  v_item qarar_meetings.agenda_items%rowtype;
  v_meeting qarar_meetings.meetings%rowtype;
  v_setting qarar_meetings.agenda_item_download_settings%rowtype;
  v_previous boolean;
begin
  select * into v_item
  from qarar_meetings.agenda_items
  where id = p_agenda_item_id
    and organization_id = qarar_iam.current_organization_id();
  if v_item.id is null then
    raise exception using errcode = 'P0002', message = 'البند غير موجود.';
  end if;

  select * into v_meeting
  from qarar_meetings.meetings
  where id = v_item.meeting_id and organization_id = v_item.organization_id;

  if not qarar_iam.has_unit_role_code(
    v_meeting.governance_unit_id, array['council_chair', 'council_rapporteur']
  ) then
    raise exception using errcode = '42501',
      message = 'إذن تنزيل مرفقات البند من اختصاص رئيس المجلس أو مقرره.';
  end if;
  if v_meeting.status in ('closed', 'archived', 'cancelled', 'not_held') then
    raise exception using errcode = '23514',
      message = 'لا يتغير إذن التنزيل بعد انتهاء الاجتماع.';
  end if;
  if p_allowed is null or p_expected_revision is null or p_expected_revision < 0 then
    raise exception using errcode = '22023',
      message = 'أعد تحميل الاجتماع قبل تغيير إذن التنزيل.';
  end if;

  insert into qarar_meetings.agenda_item_download_settings(
    agenda_item_id, organization_id, attachments_downloadable
  ) values (v_item.id, v_item.organization_id, false)
  on conflict (agenda_item_id) do nothing;

  select * into v_setting
  from qarar_meetings.agenda_item_download_settings
  where agenda_item_id = v_item.id and organization_id = v_item.organization_id
  for update;

  if v_setting.revision <> p_expected_revision then
    raise exception using errcode = 'PT409',
      message = 'تغيّر إذن التنزيل من شاشة أخرى، فحُدّثت الشاشة. أعد المحاولة.';
  end if;

  v_previous := v_setting.attachments_downloadable;
  update qarar_meetings.agenda_item_download_settings
  set attachments_downloadable = p_allowed,
      revision = revision + 1,
      updated_at = clock_timestamp(),
      updated_by_user_id = auth.uid()
  where agenda_item_id = v_item.id and organization_id = v_item.organization_id
  returning * into v_setting;

  perform qarar_audit.append_audit_log(
    v_item.organization_id, 'meetings.agenda.downloads', 'agenda_items', v_item.id,
    jsonb_build_object(
      'meeting_id', v_meeting.id,
      'previous_attachments_downloadable', v_previous,
      'attachments_downloadable', p_allowed,
      'revision', v_setting.revision
    )
  );

  return jsonb_build_object(
    'agenda_item_id', v_item.id,
    'attachments_downloadable', v_setting.attachments_downloadable,
    'revision', v_setting.revision
  );
end;
$function$;

notify pgrst, 'reload schema';
commit;
