-- 12 December 2026: adding a member whose own membership of the same role was disabled from the user page, or
-- ended today, reactivates or follows that membership instead of failing on the overlap with a message telling the
-- admin to end a membership that is not even active.
-- Impact map: docs/engineering/impact/MINUTES_WORDING_AND_LEADER_REAPPOINTMENT_20261212_AR.md
begin;

CREATE OR REPLACE FUNCTION qarar_iam.admin_add_council_member(p_council_id uuid, p_user_id uuid, p_role_id uuid, p_membership_title text, p_start_date date, p_end_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'qarar_iam'
AS $function$
declare
 o uuid:=qarar_iam.current_organization_id();
 v_id uuid;
 changed timestamptz;
 conflict_role text;
 conflict_start date;
 conflict_end date;
 own_previous qarar_iam.memberships;
begin
 perform qarar_iam.assert_permission('governance.memberships.manage',p_council_id);
 if p_start_date is null or(p_end_date is not null and p_end_date<p_start_date)
 then raise exception using errcode='22023',message='فترة العضوية غير صالحة';end if;
 if not exists(select 1 from qarar_core.governance_units u join qarar_core.governance_unit_types t
  on t.id=u.unit_type_id and t.organization_id=u.organization_id
  where u.id=p_council_id and u.organization_id=o and u.status<>'archived' and t.is_council_type)
 then raise exception using errcode='P0002',message='المجلس غير موجود أو مؤرشف';end if;
 if not exists(select 1 from qarar_iam.users where id=p_user_id and organization_id=o and status='active')
 then raise exception using errcode='23503',message='المستخدم غير موجود أو غير نشط';end if;
 if not exists(select 1 from qarar_iam.roles where id=p_role_id and organization_id=o
  and is_active and role_scope='governance_unit')
 then raise exception using errcode='23503',message='الدور غير موجود أو غير نشط';end if;

 -- The same person's own membership of this role that is disabled, or ended but still overlapping the new
 -- period (ended today, added again today). A disabled one is reactivated with the period now chosen; an ended
 -- one closes the day before the new period, or is reopened when it began on or after it. Only an active
 -- overlapping membership is a real conflict.
 select m.* into own_previous from qarar_iam.memberships m
 where m.organization_id=o and m.user_id=p_user_id and m.governance_unit_id=p_council_id and m.role_id=p_role_id
   and m.membership_status<>'active'
   -- History stays history: an ended period counts only when it ended today or later.
   and (m.membership_status='inactive' or coalesce(m.end_date,'infinity'::date)>=current_date)
   and daterange(m.start_date,coalesce(m.end_date+1,'infinity'::date),'[)') &&
       daterange(p_start_date,coalesce(p_end_date+1,'infinity'::date),'[)')
 order by m.start_date desc limit 1 for update;
 if own_previous.id is not null and not exists(select 1 from qarar_iam.memberships m
   where m.organization_id=o and m.user_id=p_user_id and m.governance_unit_id=p_council_id and m.role_id=p_role_id
     and m.id<>own_previous.id
     and daterange(m.start_date,coalesce(m.end_date+1,'infinity'::date),'[)') &&
         daterange(least(own_previous.start_date,p_start_date),coalesce(p_end_date+1,'infinity'::date),'[)')) then
  if own_previous.membership_status='inactive' or own_previous.start_date>=p_start_date then
   update qarar_iam.memberships set membership_status='active',
     start_date=case when own_previous.membership_status='inactive' then least(start_date,p_start_date) else p_start_date end,
     end_date=p_end_date,membership_title=coalesce(nullif(btrim(p_membership_title),''),membership_title)
   where id=own_previous.id returning memberships.id,updated_at into v_id,changed;
   perform qarar_audit.append_audit_log(o,'council.membership.reactivated','membership',v_id,
    jsonb_build_object('council_id',p_council_id,'user_id',p_user_id,'role_id',p_role_id,
     'previous_status',own_previous.membership_status,'start_date',p_start_date,'end_date',p_end_date));
   return jsonb_build_object('id',v_id,'membership_status','active','updated_at',changed,'reactivated',true);
  end if;
  update qarar_iam.memberships set end_date=p_start_date-1 where id=own_previous.id;
 end if;

 select r.name_ar,m.start_date,m.end_date
 into conflict_role,conflict_start,conflict_end
 from qarar_iam.memberships m
 join qarar_iam.roles r on r.id=m.role_id and r.organization_id=m.organization_id
 where m.organization_id=o and m.user_id=p_user_id
   and m.governance_unit_id=p_council_id and m.role_id=p_role_id
   and daterange(m.start_date,coalesce(m.end_date+1,'infinity'::date),'[)') &&
       daterange(p_start_date,coalesce(p_end_date+1,'infinity'::date),'[)')
 order by m.start_date desc limit 1;
 if conflict_role is not null then
   raise exception using errcode='23P01',message=format(
    'لا يمكن إضافة العضوية: توجد فترة متداخلة للدور «%s» من %s إلى %s. غيّر تاريخ البداية أو أنهِ العضوية السابقة أولاً.',
    conflict_role,to_char(conflict_start,'YYYY-MM-DD'),coalesce(to_char(conflict_end,'YYYY-MM-DD'),'مستمرة'));
 end if;

 begin
  insert into qarar_iam.memberships(organization_id,user_id,governance_unit_id,role_id,
   membership_title,membership_status,start_date,end_date)
  values(o,p_user_id,p_council_id,p_role_id,nullif(btrim(p_membership_title),''),
   'active',p_start_date,p_end_date)returning memberships.id,updated_at into v_id,changed;
 exception when exclusion_violation or unique_violation then
  raise exception using errcode='23P01',message='تعذر إضافة العضوية بسبب تعارض متزامن. حدّث بيانات المجلس ثم أعد المحاولة.';
 end;
 perform qarar_audit.append_audit_log(o,'council.membership.added','membership',v_id,
  jsonb_build_object('council_id',p_council_id,'user_id',p_user_id,'role_id',p_role_id,
   'start_date',p_start_date,'end_date',p_end_date));
 return jsonb_build_object('id',v_id,'membership_status','active','updated_at',changed);
end $function$;

-- The same rule for leadership: only a disabled period, or one that ended today or later, is closed or reopened.
CREATE OR REPLACE FUNCTION qarar_iam.admin_assign_council_leadership(p_council_id uuid, p_role_code text, p_user_id uuid, p_effective_date date, p_reason text, p_expected_updated_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'qarar_iam'
AS $function$
declare o uuid:=qarar_iam.current_organization_id();r uuid;other_code text;
 dual_allowed boolean;old_membership qarar_iam.memberships;own_previous qarar_iam.memberships;new_id uuid;changed timestamptz;
begin
 perform qarar_iam.assert_permission('governance.leadership.assign',p_council_id);
 perform pg_advisory_xact_lock(hashtextextended(o::text||':'||p_council_id::text,0));
 if p_role_code not in('council_chair','council_rapporteur') or p_effective_date is null
  or nullif(btrim(p_reason),'') is null
 then raise exception using errcode='22023',message='دور القيادة وتاريخ النفاذ والسبب مطلوبة';end if;
 select allow_dual_leadership into dual_allowed from qarar_core.governance_units u
 join qarar_core.governance_unit_types t on t.id=u.unit_type_id and t.organization_id=u.organization_id
 where u.id=p_council_id and u.organization_id=o and u.status<>'archived' and t.is_council_type
  and u.updated_at=p_expected_updated_at;
 if dual_allowed is null then
  if exists(select 1 from qarar_core.governance_units where id=p_council_id and organization_id=o)
  then raise exception using errcode='PT409',message='تم تعديل المجلس؛ حدّث البيانات';end if;
  raise exception using errcode='P0002',message='المجلس غير موجود أو مؤرشف';
 end if;
 select id into r from qarar_iam.roles where organization_id=o and code=p_role_code
  and is_active and role_scope='governance_unit';
 if r is null then raise exception using errcode='23503',message='دور القيادة غير مهيأ داخل المؤسسة';end if;
 if not exists(select 1 from qarar_iam.memberships m join qarar_iam.roles mr
   on mr.id=m.role_id and mr.organization_id=m.organization_id
  where m.organization_id=o and m.governance_unit_id=p_council_id and m.user_id=p_user_id
   and m.membership_status='active' and m.start_date<=p_effective_date
   and(m.end_date is null or m.end_date>=p_effective_date)
   and mr.code not in('council_chair','council_rapporteur'))
 then raise exception using errcode='23503',message='يجب أن يكون القائد عضوًا فعالًا في المجلس';end if;
 other_code:=case p_role_code when 'council_chair' then 'council_rapporteur' else 'council_chair'end;
 if not dual_allowed and exists(select 1 from qarar_iam.memberships m join qarar_iam.roles rr
   on rr.id=m.role_id and rr.organization_id=m.organization_id
  where m.organization_id=o and m.governance_unit_id=p_council_id and m.user_id=p_user_id
   and rr.code=other_code and m.membership_status='active' and m.start_date<=p_effective_date
   and(m.end_date is null or m.end_date>=p_effective_date))
 then raise exception using errcode='23514',message='لا يسمح المجلس بازدواج أدوار القيادة';end if;
 select m.* into old_membership from qarar_iam.memberships m where m.organization_id=o
  and m.governance_unit_id=p_council_id and m.role_id=r and m.membership_status='active'
  and m.start_date<=p_effective_date and(m.end_date is null or m.end_date>=p_effective_date)
  order by m.start_date desc limit 1 for update;
 if old_membership.user_id=p_user_id then
  return jsonb_build_object('membership_id',old_membership.id,'role_code',p_role_code,
   'user_id',p_user_id,'effective_date',p_effective_date,'idempotent_replay',true);
 end if;
 if old_membership.id is not null then
  if p_effective_date<=old_membership.start_date then
   raise exception using errcode='22023',message='تاريخ القيادة الجديدة يجب أن يلي بداية القيادة الحالية';end if;
  update qarar_iam.memberships set membership_status='ended',end_date=p_effective_date-1
   where id=old_membership.id;
 end if;
 -- The same person's own earlier period of this role that has not ended before the new date: a chair whose
 -- period was ended today and is appointed again today. A period that began before the new date now closes the
 -- day before it; one that began on or after it is reopened instead of being duplicated.
 select m.* into own_previous from qarar_iam.memberships m where m.organization_id=o
  and m.governance_unit_id=p_council_id and m.role_id=r and m.user_id=p_user_id
  and m.membership_status<>'active' and coalesce(m.end_date,'infinity'::date)>=p_effective_date
  -- History stays history: an ended period counts only when it ended today or later.
  and (m.membership_status='inactive' or coalesce(m.end_date,'infinity'::date)>=current_date)
  order by m.start_date desc limit 1 for update;
 if own_previous.id is not null and own_previous.start_date>=p_effective_date then
  update qarar_iam.memberships set membership_status='active',start_date=p_effective_date,end_date=null,
   membership_title=case p_role_code when 'council_chair' then 'رئيس المجلس' else 'مقرر المجلس'end
   where id=own_previous.id returning id into new_id;
 else
  if own_previous.id is not null then
   update qarar_iam.memberships set end_date=p_effective_date-1 where id=own_previous.id;
  end if;
  begin
   insert into qarar_iam.memberships(organization_id,user_id,governance_unit_id,role_id,
    membership_title,membership_status,start_date)
   values(o,p_user_id,p_council_id,r,case p_role_code when 'council_chair' then 'رئيس المجلس' else 'مقرر المجلس'end,
    'active',p_effective_date)returning id into new_id;
  exception when exclusion_violation or unique_violation then
   raise exception using errcode='23P01',
    message='لهذا المستخدم فترة أخرى في الدور نفسه تتداخل مع تاريخ السريان؛ اختر تاريخاً بعدها أو عدّل الفترة السابقة من صفحة المستخدم.',
    detail='council.leadership.overlapping_period';
  end;
 end if;
 changed:=p_expected_updated_at;
 perform qarar_audit.append_audit_log(o,'council.leadership.changed','governance_unit',p_council_id,
  jsonb_build_object('role_code',p_role_code,'from_user_id',old_membership.user_id,
   'to_user_id',p_user_id,'effective_date',p_effective_date,'reason',btrim(p_reason)));
 return jsonb_build_object('membership_id',new_id,'role_code',p_role_code,'user_id',p_user_id,
  'effective_date',p_effective_date,'council_updated_at',changed,'idempotent_replay',false);
end $function$;

notify pgrst, 'reload schema';
commit;
