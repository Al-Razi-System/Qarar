-- A signer's «إعادة» is a reasoned request decided by the council chair; the chair or rapporteur withdraws the
-- minutes for editing; signatures of a withdrawn version are kept with that version, never deleted.
-- Owner decision: 8 December 2026. Impact map: docs/engineering/impact/MINUTES_RETURN_REQUEST_TO_CHAIR_20261208_AR.md
begin;
create extension if not exists pgtap;
select plan(30);
insert into public.organizations(id,code,name_ar) values('85000000-0000-0000-0000-000000000001','s185','طلب إعادة المحضر');
insert into auth.users(id,email) values
('85000000-0000-0000-0000-000000000011','chair@s185.test'),
('85000000-0000-0000-0000-000000000012','rapporteur@s185.test'),
('85000000-0000-0000-0000-000000000013','member-a@s185.test'),
('85000000-0000-0000-0000-000000000014','member-b@s185.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('85000000-0000-0000-0000-000000000011','85000000-0000-0000-0000-000000000001','chair@s185.test','الرئيس'),
('85000000-0000-0000-0000-000000000012','85000000-0000-0000-0000-000000000001','rapporteur@s185.test','المقرر'),
('85000000-0000-0000-0000-000000000013','85000000-0000-0000-0000-000000000001','member-a@s185.test','العضو أ'),
('85000000-0000-0000-0000-000000000014','85000000-0000-0000-0000-000000000001','member-b@s185.test','العضو ب');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('85000000-0000-0000-0000-000000000021','85000000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('85000000-0000-0000-0000-000000000022','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000021','main','المجلس');
update qarar_core.governance_units set minute_approval_rule='all_present_members' where id='85000000-0000-0000-0000-000000000022';
delete from public.roles where organization_id='85000000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('85000000-0000-0000-0000-000000000031','85000000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('85000000-0000-0000-0000-000000000032','85000000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('85000000-0000-0000-0000-000000000033','85000000-0000-0000-0000-000000000001','s185_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('85000000-0000-0000-0000-000000000061','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000011','85000000-0000-0000-0000-000000000022','85000000-0000-0000-0000-000000000031'),
('85000000-0000-0000-0000-000000000062','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000012','85000000-0000-0000-0000-000000000022','85000000-0000-0000-0000-000000000032'),
('85000000-0000-0000-0000-000000000063','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000013','85000000-0000-0000-0000-000000000022','85000000-0000-0000-0000-000000000033'),
('85000000-0000-0000-0000-000000000064','85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000014','85000000-0000-0000-0000-000000000022','85000000-0000-0000-0000-000000000033');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('85000000-0000-0000-0000-000000000081','85000000-0000-0000-0000-000000000001','M185','85000000-0000-0000-0000-000000000022','اجتماع طلب الإعادة',current_date,'85000000-0000-0000-0000-000000000011','waiting_for_minutes');
update qarar_meetings.meetings set quorum_status='met' where id='85000000-0000-0000-0000-000000000081';
-- The roster is the fixture here; quorum is not under test.
alter table qarar_attendance.attendance_records disable trigger auto_calculate_quorum;
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status,verification_status)
select '85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000081',m.user_id,m.id,'present','verified'
from qarar_iam.memberships m where m.governance_unit_id='85000000-0000-0000-0000-000000000022';
alter table qarar_attendance.attendance_records enable trigger auto_calculate_quorum;

create temp table t185(k text primary key, v text) on commit drop;
grant all on t185 to authenticated;

set local role authenticated;
-- The rapporteur drafts and submits version 1.
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000012","role":"authenticated"}';
select api_v1.save_meeting_minutes_draft('85000000-0000-0000-0000-000000000081','النسخة الأولى من المحضر قبل استكمال النواقص');
select api_v1.submit_meeting_minutes('85000000-0000-0000-0000-000000000081','النسخة الأولى من المحضر قبل استكمال النواقص',
  (api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz);

-- Member B signs version 1.
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000014","role":"authenticated"}';
select api_v1.sign_meeting_minutes_approval((a->>'id')::uuid, '[[[0,0],[10,10]]]'::jsonb, (a->>'updated_at')::timestamptz)
from jsonb_array_elements(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->'approvals') a where (a->>'can_respond')::boolean;

-- Member A asks for a return through the frozen v1 contract: a request, not a return.
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000013","role":"authenticated"}';
insert into t185 select 'a_approval', a->>'id' from jsonb_array_elements(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->'approvals') a where (a->>'can_respond')::boolean;
select throws_ok($$select api_v2.request_minutes_return_v2((select v::uuid from t185 where k='a_approval'),'قصير',null)$$,'22023',null,'a return request needs a reason');
select lives_ok($$select api_v1.respond_meeting_minutes_approval((select v::uuid from t185 where k='a_approval'),'return','بند التعيينات ناقص في المحضر',
  (select (a->>'updated_at')::timestamptz from jsonb_array_elements(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->'approvals') a where (a->>'can_respond')::boolean))$$,
  'a signer asks for a return');
select is(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'status','ready_for_approval','a return request leaves the minutes with the signers');
select is((select count(*)::int from jsonb_array_elements(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->'approvals') a where a->>'approval_status'='approved'),1,'a return request keeps the signature already given');
select is((select count(*)::int from jsonb_array_elements(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->'return_requests') r where r->>'status'='pending'),1,'the requester sees the pending request');
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000014","role":"authenticated"}';
select is((api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'pending_return_requests')::int,1,'another signer is told a return is under review');
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000013","role":"authenticated"}';
select throws_ok($$select api_v2.request_minutes_return_v2((select v::uuid from t185 where k='a_approval'),'طلب ثانٍ والأول قيد النظر',null)$$,'23514',null,'one pending request per signer');

-- The chair is told; the rapporteur may not decide.
reset role;
select is((select count(*)::int from qarar_governance.user_notifications where user_id='85000000-0000-0000-0000-000000000011' and source_type='minute_return_request'),1,'the chair is notified of the request');
insert into t185 select 'request', id::text from qarar_minutes.minute_return_requests where requested_by_user_id='85000000-0000-0000-0000-000000000013';
insert into t185 select 'request_updated', updated_at::text from qarar_minutes.minute_return_requests where requested_by_user_id='85000000-0000-0000-0000-000000000013';
set local role authenticated;
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000012","role":"authenticated"}';
select is((api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'viewer_can_decide_returns')::boolean,false,'the rapporteur is not offered the decision');
select throws_ok($$select api_v2.decide_minutes_return_request_v2((select v::uuid from t185 where k='request'),'accept','موافقة على الإعادة',(select v::timestamptz from t185 where k='request_updated'))$$,'42501',null,'only the chair decides a return request');

-- The chair rejects with a reason.
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000011","role":"authenticated"}';
select is((api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'viewer_can_decide_returns')::boolean,true,'the chair is offered the decision');
select throws_ok($$select api_v2.decide_minutes_return_request_v2((select v::uuid from t185 where k='request'),'reject','',(select v::timestamptz from t185 where k='request_updated'))$$,'22023',null,'a rejection needs a reason');
select throws_ok($$select api_v2.decide_minutes_return_request_v2((select v::uuid from t185 where k='request'),'reject','البند مذكور في الملحق',now()-interval '1 day')$$,'PT409',null,'a stale decision is a conflict');
select lives_ok($$select api_v2.decide_minutes_return_request_v2((select v::uuid from t185 where k='request'),'reject','البند مذكور في الملحق',(select v::timestamptz from t185 where k='request_updated'))$$,'the chair rejects the request');
select is(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'status','ready_for_approval','a rejected request leaves the minutes for signature');
reset role;
select is((select status from qarar_minutes.minute_return_requests where id=(select v::uuid from t185 where k='request')),'rejected','the request records the rejection');
select is((select count(*)::int from qarar_governance.user_notifications where user_id='85000000-0000-0000-0000-000000000013' and source_type='minute_return_request'),1,'the requester is told of the decision');

-- Member A asks again and the chair accepts: the minutes return for editing, signatures are archived.
set local role authenticated;
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000013","role":"authenticated"}';
select lives_ok($$select api_v2.request_minutes_return_v2((select v::uuid from t185 where k='a_approval'),'ما زال بند التعيينات ناقصاً',null)$$,'a signer asks again after a rejection');
reset role;
delete from t185 where k in ('request','request_updated');
insert into t185 select 'request', id::text from qarar_minutes.minute_return_requests where requested_by_user_id='85000000-0000-0000-0000-000000000013' and status='pending';
insert into t185 select 'request_updated', updated_at::text from qarar_minutes.minute_return_requests where requested_by_user_id='85000000-0000-0000-0000-000000000013' and status='pending';
set local role authenticated;
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000011","role":"authenticated"}';
select lives_ok($$select api_v2.decide_minutes_return_request_v2((select v::uuid from t185 where k='request'),'accept',null,(select v::timestamptz from t185 where k='request_updated'))$$,'the chair accepts the request');
select is(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'status','draft','an accepted request returns the minutes to draft');
select is(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'content_draft','النسخة الأولى من المحضر قبل استكمال النواقص','the withdrawn text is the draft to edit');
select ok(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'content_final' is null,'the withdrawn text is no longer the final text');
select is(jsonb_array_length(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->'approvals'),0,'no live signature request remains on the withdrawn text');
reset role;
select is((select status from qarar_meetings.meetings where id='85000000-0000-0000-0000-000000000081'),'waiting_for_minutes','the meeting is back to minutes drafting');
select is((select count(*)::int from qarar_minutes.minute_version_approvals va join qarar_minutes.minute_versions v on v.id=va.version_id
  where v.version_no=1 and va.organization_id='85000000-0000-0000-0000-000000000001' and va.approval_status='approved' and va.signature_hash is not null and va.signed_content_hash=v.final_content_hash),1,
  'the signature on version 1 is kept with version 1');
select is((select count(*)::int from qarar_minutes.minute_version_approvals va join qarar_minutes.minute_versions v on v.id=va.version_id where v.version_no=1 and va.organization_id='85000000-0000-0000-0000-000000000001'),4,
  'every signature request of version 1 is archived');

-- A member may not withdraw; the rapporteur withdraws version 2 directly.
set local role authenticated;
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000012","role":"authenticated"}';
select api_v1.submit_meeting_minutes('85000000-0000-0000-0000-000000000081','النسخة الثانية من المحضر بعد استكمال بند التعيينات',
  (api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz);
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000014","role":"authenticated"}';
select throws_ok($$select api_v2.withdraw_minutes_for_edit_v2('85000000-0000-0000-0000-000000000081','سحب من عضو غير مخول',(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz)$$,'42501',null,'a member does not withdraw the minutes');
set local "request.jwt.claims"='{"sub":"85000000-0000-0000-0000-000000000012","role":"authenticated"}';
select is((api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'viewer_can_withdraw')::boolean,true,'the rapporteur is offered the withdrawal');
select lives_ok($$select api_v2.withdraw_minutes_for_edit_v2('85000000-0000-0000-0000-000000000081','تصحيح اسم أحد الحاضرين',(api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz)$$,'the rapporteur withdraws the minutes for editing');
select is((api_v1.get_meeting_minutes('85000000-0000-0000-0000-000000000081')->>'withdrawn_versions')::int,2,'both withdrawn versions are listed');
select * from finish();
rollback;
