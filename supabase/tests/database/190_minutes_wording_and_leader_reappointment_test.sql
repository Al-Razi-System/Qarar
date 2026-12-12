-- Two defects reported from the first real use on 12 December 2026.
-- A. The rapporteur reworded decisions inside the minutes; the minutes could not be sent because the decision
--    record still held the old wording, and the minutes screen had no way to adopt the minutes wording.
--    The minutes read now carries each decision's version token and whether the viewer may reword decisions.
-- B. A chair whose leadership was ended today could not be appointed again today: the new period overlapped
--    the ended one and the database refused it with a raw exclusion error.
-- Impact map: docs/engineering/impact/MINUTES_WORDING_AND_LEADER_REAPPOINTMENT_20261212_AR.md
begin;
create extension if not exists pgtap;
select plan(14);
insert into public.organizations(id,code,name_ar) values('90100000-0000-0000-0000-000000000001','s190','صيغة القرار وإعادة التعيين');
insert into auth.users(id,email) values
('90100000-0000-0000-0000-000000000011','chair@s190.test'),
('90100000-0000-0000-0000-000000000012','rapporteur@s190.test'),
('90100000-0000-0000-0000-000000000013','member@s190.test'),
('90100000-0000-0000-0000-000000000015','admin@s190.test'),
('90100000-0000-0000-0000-000000000016','dean@s190.test'),
('90100000-0000-0000-0000-000000000017','secretary@s190.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('90100000-0000-0000-0000-000000000011','90100000-0000-0000-0000-000000000001','chair@s190.test','الرئيس'),
('90100000-0000-0000-0000-000000000012','90100000-0000-0000-0000-000000000001','rapporteur@s190.test','المقرر'),
('90100000-0000-0000-0000-000000000013','90100000-0000-0000-0000-000000000001','member@s190.test','العضو'),
('90100000-0000-0000-0000-000000000015','90100000-0000-0000-0000-000000000001','admin@s190.test','مدير النظام'),
('90100000-0000-0000-0000-000000000016','90100000-0000-0000-0000-000000000001','dean@s190.test','العميد'),
('90100000-0000-0000-0000-000000000017','90100000-0000-0000-0000-000000000001','secretary@s190.test','أمين المجلس');
update qarar_iam.users set is_system_admin=true where id='90100000-0000-0000-0000-000000000015';
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('90100000-0000-0000-0000-000000000021','90100000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('90100000-0000-0000-0000-000000000022','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000021','main','المجلس'),
('90100000-0000-0000-0000-000000000023','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000021','faculty','مجلس الكلية');
update qarar_core.governance_unit_types set is_council_type=true where id='90100000-0000-0000-0000-000000000021';
update qarar_core.governance_units set status='inactive' where id='90100000-0000-0000-0000-000000000023';
delete from public.roles where organization_id='90100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('90100000-0000-0000-0000-000000000031','90100000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('90100000-0000-0000-0000-000000000032','90100000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('90100000-0000-0000-0000-000000000033','90100000-0000-0000-0000-000000000001','s190_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('90100000-0000-0000-0000-000000000061','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000011','90100000-0000-0000-0000-000000000022','90100000-0000-0000-0000-000000000031'),
('90100000-0000-0000-0000-000000000062','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000012','90100000-0000-0000-0000-000000000022','90100000-0000-0000-0000-000000000032'),
('90100000-0000-0000-0000-000000000063','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000013','90100000-0000-0000-0000-000000000022','90100000-0000-0000-0000-000000000033');

-- A. A meeting with one decision whose wording the rapporteur improves inside the minutes.
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('90100000-0000-0000-0000-000000000041','90100000-0000-0000-0000-000000000001','TOP-S190','التقرير الشهري','90100000-0000-0000-0000-000000000022','90100000-0000-0000-0000-000000000011','approved');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('90100000-0000-0000-0000-000000000081','90100000-0000-0000-0000-000000000001','M190','90100000-0000-0000-0000-000000000022','اجتماع صيغة القرار',current_date,'90100000-0000-0000-0000-000000000011','waiting_for_minutes');
update qarar_meetings.meetings set quorum_status='met' where id='90100000-0000-0000-0000-000000000081';
insert into qarar_meetings.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('90100000-0000-0000-0000-000000000051','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000081','90100000-0000-0000-0000-000000000041',1);
insert into public.decisions(id,organization_id,decision_no,topic_id,meeting_id,agenda_item_id,governance_unit_id,decision_text,decision_status,issued_by_user_id) values
('90100000-0000-0000-0000-000000000071','90100000-0000-0000-0000-000000000001','DEC-S190','90100000-0000-0000-0000-000000000041','90100000-0000-0000-0000-000000000081','90100000-0000-0000-0000-000000000051','90100000-0000-0000-0000-000000000022','عقد جلسة مع عمداء الكليات للوقوف على الملاحظات.','ready_for_approval','90100000-0000-0000-0000-000000000011');
alter table qarar_attendance.attendance_records disable trigger auto_calculate_quorum;
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status,verification_status)
select '90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000081',m.user_id,m.id,'present','verified'
from qarar_iam.memberships m where m.governance_unit_id='90100000-0000-0000-0000-000000000022';
alter table qarar_attendance.attendance_records enable trigger auto_calculate_quorum;

set local role authenticated;
set local "request.jwt.claims"='{"sub":"90100000-0000-0000-0000-000000000012","role":"authenticated"}';
select api_v1.save_meeting_minutes_draft('90100000-0000-0000-0000-000000000081',
  'محضر الاجتماع. القرار: عقد جلسة مع نائب رئيس الجامعة وعمداء الكليات للوقوف على الملاحظات.');
select is(api_v1.get_meeting_minutes('90100000-0000-0000-0000-000000000081')->'decisions'->0->>'updated_at',
  (select to_jsonb(updated_at)#>>'{}' from qarar_decisions.decisions where id='90100000-0000-0000-0000-000000000071'),
  'the minutes read carries the decision version token');
select is((api_v1.get_meeting_minutes('90100000-0000-0000-0000-000000000081')->>'viewer_can_edit_decisions')::boolean,true,
  'the rapporteur may reword decisions from the minutes');
select throws_ok($$select api_v1.submit_meeting_minutes('90100000-0000-0000-0000-000000000081',
  'محضر الاجتماع. القرار: عقد جلسة مع نائب رئيس الجامعة وعمداء الكليات للوقوف على الملاحظات.',
  (api_v1.get_meeting_minutes('90100000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz)$$,
  null,null,'the reworded minutes are refused while the record holds the old wording');
select lives_ok($$select api_v1.update_meeting_decision_text('90100000-0000-0000-0000-000000000071',
  'عقد جلسة مع نائب رئيس الجامعة وعمداء الكليات للوقوف على الملاحظات.',
  (api_v1.get_meeting_minutes('90100000-0000-0000-0000-000000000081')->'decisions'->0->>'updated_at')::timestamptz)$$,
  'the rapporteur adopts the minutes wording with the token the minutes read gave');
select lives_ok($$select api_v1.submit_meeting_minutes('90100000-0000-0000-0000-000000000081',
  'محضر الاجتماع. القرار: عقد جلسة مع نائب رئيس الجامعة وعمداء الكليات للوقوف على الملاحظات.',
  (api_v1.get_meeting_minutes('90100000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz)$$,
  'the minutes are then sent to the attendees');
set local "request.jwt.claims"='{"sub":"90100000-0000-0000-0000-000000000013","role":"authenticated"}';
select is((api_v1.get_meeting_minutes('90100000-0000-0000-0000-000000000081')->>'viewer_can_edit_decisions')::boolean,false,
  'a member may not reword decisions');
set local "request.jwt.claims"='{"sub":"90100000-0000-0000-0000-000000000011","role":"authenticated"}';
select is((api_v1.get_meeting_minutes('90100000-0000-0000-0000-000000000081')->>'viewer_can_edit_decisions')::boolean,false,
  'nobody rewords decisions once the minutes are out for signature');

-- B. The dean was chair until his chair period was ended today; the secretary was appointed and removed today.
reset role;
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date) values
('90100000-0000-0000-0000-000000000065','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000016','90100000-0000-0000-0000-000000000023','90100000-0000-0000-0000-000000000033',current_date-30),
('90100000-0000-0000-0000-000000000066','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000017','90100000-0000-0000-0000-000000000023','90100000-0000-0000-0000-000000000033',current_date-30);
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date,end_date,membership_status) values
('90100000-0000-0000-0000-000000000067','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000016','90100000-0000-0000-0000-000000000023','90100000-0000-0000-0000-000000000031',current_date-30,current_date,'ended'),
('90100000-0000-0000-0000-000000000068','90100000-0000-0000-0000-000000000001','90100000-0000-0000-0000-000000000017','90100000-0000-0000-0000-000000000023','90100000-0000-0000-0000-000000000032',current_date,current_date,'ended');
set local role authenticated;
set local "request.jwt.claims"='{"sub":"90100000-0000-0000-0000-000000000013","role":"authenticated"}';
select throws_ok($$select api_v1.admin_assign_council_leadership('90100000-0000-0000-0000-000000000023','90100000-0000-0000-0000-000000000016',null,current_date,'إعادة تعيين الرئيس',
  (select updated_at from qarar_core.governance_units where id='90100000-0000-0000-0000-000000000023'))$$,
  '42501',null,'a member cannot appoint leadership');
set local "request.jwt.claims"='{"sub":"90100000-0000-0000-0000-000000000015","role":"authenticated"}';
select lives_ok($$select api_v1.admin_assign_council_leadership('90100000-0000-0000-0000-000000000023','90100000-0000-0000-0000-000000000016',null,current_date,'إعادة تعيين الرئيس',
  (select updated_at from qarar_core.governance_units where id='90100000-0000-0000-0000-000000000023'))$$,
  'the chair whose period ended today is appointed again today');
reset role;
select is((select count(*)::int from qarar_iam.memberships where governance_unit_id='90100000-0000-0000-0000-000000000023'
  and role_id='90100000-0000-0000-0000-000000000031' and membership_status='active'),1,'one active chair period');
select is((select start_date from qarar_iam.memberships where governance_unit_id='90100000-0000-0000-0000-000000000023'
  and role_id='90100000-0000-0000-0000-000000000031' and membership_status='active'),current_date,'the new period starts today');
select is((select end_date from qarar_iam.memberships where id='90100000-0000-0000-0000-000000000067'),current_date-1,
  'the ended period closes the day before, so the history does not overlap');
set local role authenticated;
set local "request.jwt.claims"='{"sub":"90100000-0000-0000-0000-000000000015","role":"authenticated"}';
select lives_ok($$select api_v1.admin_assign_council_leadership('90100000-0000-0000-0000-000000000023',null,'90100000-0000-0000-0000-000000000017',current_date,'إعادة تعيين المقرر',
  (select updated_at from qarar_core.governance_units where id='90100000-0000-0000-0000-000000000023'))$$,
  'a rapporteur appointed and removed the same day is appointed again');
reset role;
select is((select membership_status from qarar_iam.memberships where id='90100000-0000-0000-0000-000000000068'),'active',
  'the same-day period is reopened rather than duplicated');
select * from finish();
rollback;
