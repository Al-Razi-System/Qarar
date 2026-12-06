begin;
create extension if not exists pgtap;
select plan(14);
insert into qarar_core.organizations(id,code,name_ar) values('76000000-0000-0000-0000-000000000001','snap176','لقطة');
insert into auth.users(id,email) values('76000000-0000-0000-0000-000000000002','snap176a@example.test'),('76000000-0000-0000-0000-000000000005','snap176b@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values
('76000000-0000-0000-0000-000000000002','76000000-0000-0000-0000-000000000001','snap176a@example.test','مدير',true),
('76000000-0000-0000-0000-000000000005','76000000-0000-0000-0000-000000000001','snap176b@example.test','عضو بلا صلاحية',false);
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values('76000000-0000-0000-0000-000000000003','76000000-0000-0000-0000-000000000001','c','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar,status) values('76000000-0000-0000-0000-000000000004','76000000-0000-0000-0000-000000000001','76000000-0000-0000-0000-000000000003','c1','مجلس','active');
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('76000000-0000-0000-0000-000000000010','76000000-0000-0000-0000-000000000001','M-SNAP','76000000-0000-0000-0000-000000000004','اجتماع',current_date+3,'76000000-0000-0000-0000-000000000002','scheduled');

set local "request.jwt.claims"='{"sub":"76000000-0000-0000-0000-000000000002","role":"authenticated"}';
set local role authenticated;
create temporary table snap as select api_v2.get_meeting_room_snapshot_v2('76000000-0000-0000-0000-000000000010') p;
grant select on snap to authenticated;
select is((select p->'session' from snap),api_v1.get_meeting_session_detail('76000000-0000-0000-0000-000000000010'),'session equals the original contract');
select is((select p->'detail' from snap),api_v1.get_meeting_detail('76000000-0000-0000-0000-000000000010'),'detail equals the original contract');
select is((select p->'my_votes' from snap),api_v1.get_my_open_votes('76000000-0000-0000-0000-000000000010'),'my votes equal the original contract');
select is((select p->'decisions' from snap),api_v1.list_meeting_decisions('76000000-0000-0000-0000-000000000010'),'decisions equal the original contract');
select is((select p->'rounds' from snap),api_v1.list_meeting_voting_rounds('76000000-0000-0000-0000-000000000010'),'rounds equal the original contract');
select is((select p->'attachments' from snap),api_v1.list_meeting_topic_attachments('76000000-0000-0000-0000-000000000010'),'attachments equal the original contract');
select is((select p->'pending_rejections' from snap),api_v1.list_pending_rejected_vote_resolutions('76000000-0000-0000-0000-000000000010'),'pending rejections equal the original contract');
select is((select p->'referrals' from snap),api_v2.list_meeting_referrals_v2('76000000-0000-0000-0000-000000000010'),'referrals equal the original contract');
select is((select p->'assignments' from snap),api_v2.list_meeting_assignments_v2('76000000-0000-0000-0000-000000000010'),'assignments equal the original contract');
select is((select p->'timers'->'items' from snap),api_v2.list_meeting_item_timers_v2('76000000-0000-0000-0000-000000000010')->'items','timers equal the original contract');
select is((select p->'failed_sections' from snap),'[]'::jsonb,'nothing failed for a readable meeting');
reset role;
set local "request.jwt.claims"='{"sub":"76000000-0000-0000-0000-000000000005","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select api_v2.get_meeting_room_snapshot_v2('76000000-0000-0000-0000-000000000010')$$,null,null,'a user who cannot read the meeting is refused');
select throws_ok($$select api_v2.get_meeting_room_snapshot_v2('76000000-0000-0000-0000-0000000000ff')$$,null,null,'an unknown meeting is refused');
select ok(has_function_privilege('authenticated','api_v2.get_meeting_room_snapshot_v2(uuid)','execute'),'the contract is callable by signed-in users');
select * from finish();
