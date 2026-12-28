begin;
create extension if not exists pgtap;
select plan(17);
-- Fixture: one council with a chair, a rapporteur, a member and a system admin; a finished previous meeting with a decision
-- and tasks; and the meeting in progress. Ids use the 20000200... prefix.
insert into qarar_core.organizations(id,code,name_ar) values('20000200-0000-0000-0000-000000000001','title200','افتتاح');
insert into auth.users(id,email) values
('20000200-0000-0000-0000-000000000002','a200@example.test'),('20000200-0000-0000-0000-000000000005','b200@example.test'),
('20000200-0000-0000-0000-000000000006','c200@example.test'),('20000200-0000-0000-0000-000000000007','d200@example.test');
insert into qarar_iam.users(id,organization_id,email,full_name_ar,is_system_admin) values
('20000200-0000-0000-0000-000000000002','20000200-0000-0000-0000-000000000001','a200@example.test','مدير',true),
('20000200-0000-0000-0000-000000000005','20000200-0000-0000-0000-000000000001','b200@example.test','الرئيس',false),
('20000200-0000-0000-0000-000000000006','20000200-0000-0000-0000-000000000001','c200@example.test','عضو',false),
('20000200-0000-0000-0000-000000000007','20000200-0000-0000-0000-000000000001','d200@example.test','المقرر',false);
insert into qarar_core.governance_unit_types(id,organization_id,code,name_ar,is_council_type) values('20000200-0000-0000-0000-000000000003','20000200-0000-0000-0000-000000000001','c','مجلس',true);
insert into qarar_core.governance_units(id,organization_id,unit_type_id,code,name_ar,status) values('20000200-0000-0000-0000-000000000004','20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000003','c1','مجلس','active');
delete from qarar_iam.roles where organization_id='20000200-0000-0000-0000-000000000001' and code in ('council_member','council_chair','council_rapporteur');
insert into qarar_iam.roles(id,organization_id,code,name_ar,role_scope) values
('20000200-0000-0000-0000-000000000601','20000200-0000-0000-0000-000000000001','council_member','عضو','governance_unit'),
('20000200-0000-0000-0000-000000000602','20000200-0000-0000-0000-000000000001','council_chair','رئيس','governance_unit'),
('20000200-0000-0000-0000-000000000603','20000200-0000-0000-0000-000000000001','council_rapporteur','مقرر','governance_unit');
insert into qarar_iam.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date) values
('20000200-0000-0000-0000-000000000701','20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000005','20000200-0000-0000-0000-000000000004','20000200-0000-0000-0000-000000000602',current_date-90),
('20000200-0000-0000-0000-000000000702','20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000006','20000200-0000-0000-0000-000000000004','20000200-0000-0000-0000-000000000601',current_date-90),
('20000200-0000-0000-0000-000000000703','20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000007','20000200-0000-0000-0000-000000000004','20000200-0000-0000-0000-000000000603',current_date-90);
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
values('20000200-0000-0000-0000-000000000001','meetings.read','meetings','read','governance_unit','عرض الاجتماعات') on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '20000200-0000-0000-0000-000000000001',r.id,p.id from qarar_iam.roles r, public.permissions p
where r.organization_id='20000200-0000-0000-0000-000000000001' and r.code in ('council_member','council_chair','council_rapporteur')
 and p.organization_id='20000200-0000-0000-0000-000000000001' and p.code='meetings.read';
select qarar_governance.seed_topic_domains_v2('20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000002');
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('20000200-0000-0000-0000-000000000010','20000200-0000-0000-0000-000000000001','M-NOW','20000200-0000-0000-0000-000000000004','الاجتماع الحالي',current_date,'20000200-0000-0000-0000-000000000002','scheduled'),
('20000200-0000-0000-0000-000000000011','20000200-0000-0000-0000-000000000001','M-PREV','20000200-0000-0000-0000-000000000004','الاجتماع السابق',current_date-30,'20000200-0000-0000-0000-000000000002','scheduled'),
('20000200-0000-0000-0000-000000000012','20000200-0000-0000-0000-000000000001','M-LATER','20000200-0000-0000-0000-000000000004','اجتماع لم يبدأ',current_date+9,'20000200-0000-0000-0000-000000000002','scheduled');
set local session_replication_role = replica;
insert into qarar_topics.topics(id,organization_id,topic_no,title_ar,submitted_by_user_id,status,current_unit_id) values
('20000200-0000-0000-0000-000000000031','20000200-0000-0000-0000-000000000001','T-1','موضوع أول','20000200-0000-0000-0000-000000000002','approved','20000200-0000-0000-0000-000000000004'),
('20000200-0000-0000-0000-000000000032','20000200-0000-0000-0000-000000000001','T-2','موضوع ثان','20000200-0000-0000-0000-000000000002','approved','20000200-0000-0000-0000-000000000004');
insert into qarar_meetings.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('20000200-0000-0000-0000-000000000041','20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000010','20000200-0000-0000-0000-000000000031',1),
('20000200-0000-0000-0000-000000000042','20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000010','20000200-0000-0000-0000-000000000032',2),
('20000200-0000-0000-0000-000000000043','20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000011','20000200-0000-0000-0000-000000000031',1);
update qarar_meetings.meetings set status='in_progress' where id='20000200-0000-0000-0000-000000000010';
update qarar_meetings.meetings set status='closed' where id='20000200-0000-0000-0000-000000000011';
-- The academic title is shown before the name in the live room, the member card, votes, signatures and WhatsApp (28 December 2026).
insert into public.permissions(organization_id,code,module,action,context_scope,name_ar)
values('20000200-0000-0000-0000-000000000001','attendance.read','attendance','read','governance_unit','عرض الحضور'),('20000200-0000-0000-0000-000000000001','voting.read','voting','read','governance_unit','عرض التصويت') on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '20000200-0000-0000-0000-000000000001',r.id,p.id from qarar_iam.roles r, public.permissions p
where r.organization_id='20000200-0000-0000-0000-000000000001' and r.code in ('council_member','council_chair','council_rapporteur') and p.organization_id='20000200-0000-0000-0000-000000000001' and p.code in ('attendance.read','voting.read') on conflict do nothing;
insert into qarar_iam.academic_titles(id,organization_id,label_ar,sort_order) values('20000200-0000-0000-0000-000000000901','20000200-0000-0000-0000-000000000001','أ.م.د.',1) on conflict (organization_id,label_ar) do update set id=excluded.id;
update qarar_iam.users set academic_title_id='20000200-0000-0000-0000-000000000901',mobile='+967700000200' where id='20000200-0000-0000-0000-000000000005';
delete from qarar_attendance.attendance_records where meeting_id='20000200-0000-0000-0000-000000000010';
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status) values
('20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000010','20000200-0000-0000-0000-000000000005','20000200-0000-0000-0000-000000000701','present'),
('20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000010','20000200-0000-0000-0000-000000000006','20000200-0000-0000-0000-000000000702','present');
insert into qarar_minutes.meeting_minutes(id,organization_id,meeting_id,content_final,status,created_by_user_id) values
('20000200-0000-0000-0000-000000000801','20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000010','نص المحضر المحفوظ: الرئيس','ready_for_approval','20000200-0000-0000-0000-000000000005');
insert into qarar_minutes.minute_approvals(organization_id,minute_id,user_id,approval_status) values
('20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000801','20000200-0000-0000-0000-000000000005','pending'),
('20000200-0000-0000-0000-000000000001','20000200-0000-0000-0000-000000000801','20000200-0000-0000-0000-000000000006','pending');
insert into qarar_governance.notification_outbox(id,organization_id,aggregate_type,aggregate_id,event_type,payload,deduplication_key,status,lock_token,locked_at,lease_expires_at,locked_by_worker_id,last_attempt_at) values
('20000200-0000-0000-0000-000000000851','20000200-0000-0000-0000-000000000001','meeting','20000200-0000-0000-0000-000000000010','meeting.invitation','{"recipient_user_id":"20000200-0000-0000-0000-000000000005"}','t200','processing','20000200-0000-0000-0000-000000000852',now(),now()+interval '1 hour','20000200-0000-0000-0000-000000000853',now());
set local session_replication_role = origin;

create function pg_temp.name_in(p_rows jsonb, p_user text, p_key text) returns text language sql as
$$ select x->>p_key from jsonb_array_elements(p_rows) x where x->>'user_id'='20000200-0000-0000-0000-00000000000'||p_user $$;
set local "request.jwt.claims"='{"sub":"20000200-0000-0000-0000-000000000005","role":"authenticated"}';
set local "request.jwt.claim.sub"='20000200-0000-0000-0000-000000000005';
select has_function('qarar_iam','titled_name',array['uuid'],'one place builds the displayed name');
select is(qarar_attendance.get_meeting_session_detail('20000200-0000-0000-0000-000000000010')#>>'{viewer,full_name_ar}','أ.م.د. الرئيس','the live room greets the viewer with the title');
select is(pg_temp.name_in(qarar_attendance.get_meeting_session_detail('20000200-0000-0000-0000-000000000010')->'attendance','5','full_name_ar'),'أ.م.د. الرئيس','the seat shows the title');
select is(pg_temp.name_in(qarar_attendance.get_meeting_session_detail('20000200-0000-0000-0000-000000000010')->'attendance','6','full_name_ar'),'عضو','a person without a title keeps the plain name');
select is(qarar_attendance.get_meeting_session_detail('20000200-0000-0000-0000-000000000010')#>>'{attendance,0,user_id}','20000200-0000-0000-0000-000000000005','the list stays ordered by the plain name');
select is(pg_temp.name_in(qarar_attendance.list_meeting_member_profiles('20000200-0000-0000-0000-000000000010')->'members','5','full_name_ar'),'أ.م.د. الرئيس','the member card shows the title');
select is(pg_temp.name_in(qarar_minutes.get_meeting_minutes('20000200-0000-0000-0000-000000000010')->'approvals','5','name_ar'),'أ.م.د. الرئيس','the signature shows the title');
select is(pg_temp.name_in(qarar_minutes.get_meeting_minutes('20000200-0000-0000-0000-000000000010')->'approvals','6','name_ar'),'عضو','an untitled signer keeps the plain name');
select is(qarar_minutes.get_meeting_minutes('20000200-0000-0000-0000-000000000010')->>'content_final','نص المحضر المحفوظ: الرئيس','the saved minutes text is not touched');
select is(qarar_minutes.display_name('20000200-0000-0000-0000-000000000005'),'أ.م.د. الرئيس','new minutes still print title then name, once');
select is((select x->>'name_ar' from jsonb_array_elements(qarar_meetings.list_meeting_assignments('20000200-0000-0000-0000-000000000010')#>'{options,users}') x where x->>'id'='20000200-0000-0000-0000-000000000005'),'أ.م.د. الرئيس','assignment choices show the title');
set local "request.jwt.claims"='{"role":"service_role"}';
set local "request.jwt.claim.role"='service_role';
select is(qarar_governance.get_notification_dispatch_context_base('20000200-0000-0000-0000-000000000851','20000200-0000-0000-0000-000000000852')->>'recipient_name_ar','أ.م.د. الرئيس','the WhatsApp greeting shows the title');
set local "request.jwt.claim.role"='authenticated';
select ok(not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname||'.'||p.proname in
 ('qarar_voting.get_voting_round_detail','qarar_voting.list_meeting_voting_rounds','qarar_voting.close_voting_round_by_chair','qarar_voting.list_chair_vote_closures','qarar_minutes.get_minutes_amendments',
  'qarar_meetings.get_completed_meeting_record','qarar_meetings.minutes_assignment_lines','qarar_meetings.opening_item_view','qarar_meetings.meeting_agenda_structure','qarar_meetings.preview_meeting_assignment_targets','qarar_meetings.search_meeting_assignment_options')
 and p.prosrc !~ 'qarar_iam\.titled_name\('),'votes, amendments, assignments and records build the name from the same place');
select ok(not coalesce(has_function_privilege('authenticated',to_regprocedure('qarar_iam.titled_name(uuid)'),'execute'),true),'signed-in users cannot call the name function directly');
select ok(not coalesce(has_function_privilege('anon',to_regprocedure('qarar_iam.titled_name(uuid)'),'execute'),true),'anonymous users cannot call it');
select ok(not exists(select 1 from unnest(array['attendance','voting','minutes','meetings','governance']) m where not coalesce(has_function_privilege('qarar_'||m||'_executor',to_regprocedure('qarar_iam.titled_name(uuid)'),'execute'),false)),'every module that shows the name can call it');
select ok(not has_table_privilege('qarar_minutes_executor','qarar_iam.academic_titles','select'),'the minutes no longer read the titles table directly');
select * from finish();
rollback;
