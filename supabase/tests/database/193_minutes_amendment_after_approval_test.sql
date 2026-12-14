-- The council chair and rapporteur amend approved minutes for a spelling, wording or language error: the text is
-- rewritten and both sign the amendment; the original text and every attendee signature are kept.
-- Owner decision: 14 December 2026. Impact map: docs/engineering/impact/MINUTES_AMENDMENT_AFTER_APPROVAL_20261214_AR.md
begin;
create extension if not exists pgtap;
select plan(44);
insert into public.organizations(id,code,name_ar) values('93100000-0000-0000-0000-000000000001','s193','تعديل المحضر');
insert into auth.users(id,email) values
('93100000-0000-0000-0000-000000000011','chair@s193.test'),
('93100000-0000-0000-0000-000000000012','rapporteur@s193.test'),
('93100000-0000-0000-0000-000000000013','member@s193.test'),
('93100000-0000-0000-0000-000000000014','outsider@s193.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('93100000-0000-0000-0000-000000000011','93100000-0000-0000-0000-000000000001','chair@s193.test','الرئيس'),
('93100000-0000-0000-0000-000000000012','93100000-0000-0000-0000-000000000001','rapporteur@s193.test','المقرر'),
('93100000-0000-0000-0000-000000000013','93100000-0000-0000-0000-000000000001','member@s193.test','العضو'),
('93100000-0000-0000-0000-000000000014','93100000-0000-0000-0000-000000000001','outsider@s193.test','من خارج المجلس');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('93100000-0000-0000-0000-000000000021','93100000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('93100000-0000-0000-0000-000000000022','93100000-0000-0000-0000-000000000001','93100000-0000-0000-0000-000000000021','main','المجلس'),
('93100000-0000-0000-0000-000000000023','93100000-0000-0000-0000-000000000001','93100000-0000-0000-0000-000000000021','other','مجلس آخر');
update qarar_core.governance_units set minute_approval_rule='all_present_members' where id='93100000-0000-0000-0000-000000000022';
delete from public.roles where organization_id='93100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('93100000-0000-0000-0000-000000000031','93100000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('93100000-0000-0000-0000-000000000032','93100000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('93100000-0000-0000-0000-000000000033','93100000-0000-0000-0000-000000000001','s193_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('93100000-0000-0000-0000-000000000061','93100000-0000-0000-0000-000000000001','93100000-0000-0000-0000-000000000011','93100000-0000-0000-0000-000000000022','93100000-0000-0000-0000-000000000031'),
('93100000-0000-0000-0000-000000000062','93100000-0000-0000-0000-000000000001','93100000-0000-0000-0000-000000000012','93100000-0000-0000-0000-000000000022','93100000-0000-0000-0000-000000000032'),
('93100000-0000-0000-0000-000000000063','93100000-0000-0000-0000-000000000001','93100000-0000-0000-0000-000000000013','93100000-0000-0000-0000-000000000022','93100000-0000-0000-0000-000000000033'),
-- The outsider chairs another council: a chair role elsewhere gives no authority here.
('93100000-0000-0000-0000-000000000064','93100000-0000-0000-0000-000000000001','93100000-0000-0000-0000-000000000014','93100000-0000-0000-0000-000000000023','93100000-0000-0000-0000-000000000031');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('93100000-0000-0000-0000-000000000081','93100000-0000-0000-0000-000000000001','M193','93100000-0000-0000-0000-000000000022','اجتماع تعديل المحضر',current_date,'93100000-0000-0000-0000-000000000011','waiting_for_minutes');
update qarar_meetings.meetings set quorum_status='met' where id='93100000-0000-0000-0000-000000000081';
alter table qarar_attendance.attendance_records disable trigger auto_calculate_quorum;
insert into qarar_attendance.attendance_records(organization_id,meeting_id,user_id,membership_id,attendance_status,verification_status)
select '93100000-0000-0000-0000-000000000001','93100000-0000-0000-0000-000000000081',m.user_id,m.id,'present','verified'
from qarar_iam.memberships m where m.governance_unit_id='93100000-0000-0000-0000-000000000022';
alter table qarar_attendance.attendance_records enable trigger auto_calculate_quorum;

create temp table t193(k text primary key, v text) on commit drop;
grant all on t193 to authenticated;
create function pg_temp.as_user(p uuid) returns void language sql as $$select set_config('request.jwt.claims', json_build_object('sub',p,'role','authenticated')::text, true)$$;
create function pg_temp.minutes() returns jsonb language sql as $$select api_v1.get_meeting_minutes('93100000-0000-0000-0000-000000000081')$$;
create function pg_temp.sign_mine() returns jsonb language sql as $$
  select api_v1.sign_meeting_minutes_approval((a->>'id')::uuid,'[[[0,0],[10,10]]]'::jsonb,(a->>'updated_at')::timestamptz)
  from jsonb_array_elements(pg_temp.minutes()->'approvals') a where (a->>'can_respond')::boolean $$;
create function pg_temp.amendments() returns jsonb language sql as $$select api_v2.get_minutes_amendments_v2('93100000-0000-0000-0000-000000000081')$$;
create function pg_temp.open_one() returns jsonb language sql as $$select pg_temp.amendments()->'open'$$;
create function pg_temp.start(p_kind text default 'spelling', p_reason text default 'تصحيح اسم الطالب في البند الثاني', p_key uuid default gen_random_uuid()) returns jsonb language sql as $$
  select api_v2.start_minutes_amendment_v2('93100000-0000-0000-0000-000000000081',p_kind,p_reason,p_key)$$;
create function pg_temp.save(p_text text) returns jsonb language sql as $$
  select api_v2.save_minutes_amendment_v2((pg_temp.open_one()->>'id')::uuid,p_text,(pg_temp.open_one()->>'updated_at')::timestamptz)$$;
create function pg_temp.sign(p_confirm boolean default true) returns jsonb language sql as $$
  select api_v2.sign_minutes_amendment_v2((pg_temp.open_one()->>'id')::uuid,'[[[0,0],[5,8]]]'::jsonb,p_confirm,(pg_temp.open_one()->>'updated_at')::timestamptz)$$;
grant execute on all functions in schema pg_temp to authenticated;

select has_function('api_v2','start_minutes_amendment_v2',array['uuid','text','text','uuid'],'start contract exists');
select has_function('api_v2','sign_minutes_amendment_v2',array['uuid','jsonb','boolean','timestamp with time zone'],'sign contract exists');

set local role authenticated;
select pg_temp.as_user('93100000-0000-0000-0000-000000000012');
select api_v1.save_meeting_minutes_draft('93100000-0000-0000-0000-000000000081','نص المحضر المعتمد وفيه اسم الطالب أحمد محمد');
select api_v1.submit_meeting_minutes('93100000-0000-0000-0000-000000000081','نص المحضر المعتمد وفيه اسم الطالب أحمد محمد',(pg_temp.minutes()->>'updated_at')::timestamptz);
-- Before approval there is nothing to amend.
select throws_ok($$select pg_temp.start()$$,'55000',null,'minutes not yet approved cannot be amended');
select pg_temp.sign_mine();
select pg_temp.as_user('93100000-0000-0000-0000-000000000011'); select pg_temp.sign_mine();
select pg_temp.as_user('93100000-0000-0000-0000-000000000013'); select pg_temp.sign_mine();
reset role;
select is((select status from qarar_minutes.meeting_minutes where meeting_id='93100000-0000-0000-0000-000000000081'),'approved','the minutes are approved');
select is((select status from qarar_meetings.meetings where id='93100000-0000-0000-0000-000000000081'),'closed','the meeting is closed');
insert into t193 select 'hash', final_content_hash from qarar_minutes.meeting_minutes where meeting_id='93100000-0000-0000-0000-000000000081';
insert into t193 select 'approvals', string_agg(signed_content_hash||signature_hash, ',' order by user_id) from qarar_minutes.minute_approvals a join qarar_minutes.meeting_minutes mm on mm.id=a.minute_id where mm.meeting_id='93100000-0000-0000-0000-000000000081';
set local role authenticated;

-- Denied roles.
select pg_temp.as_user('93100000-0000-0000-0000-000000000013');
select throws_ok($$select pg_temp.start()$$,'42501',null,'a member cannot amend the minutes');
select ok(not (pg_temp.amendments()->>'viewer_can_amend')::boolean,'a member is not offered the amendment');
select pg_temp.as_user('93100000-0000-0000-0000-000000000014');
select throws_ok($$select pg_temp.start()$$,'42501',null,'the chair of another council cannot amend these minutes');

-- Validation.
select pg_temp.as_user('93100000-0000-0000-0000-000000000012');
select ok((pg_temp.amendments()->>'viewer_can_amend')::boolean,'the rapporteur is offered the amendment');
select throws_ok($$select pg_temp.start('content')$$,'22023',null,'only spelling, wording or language amendments');
select throws_ok($$select pg_temp.start('spelling','قصير')$$,'22023',null,'the reason is required');

-- The rapporteur opens one; it is idempotent and only one may be open.
select lives_ok($$insert into t193 values('first', pg_temp.start('spelling','تصحيح اسم الطالب في البند الثاني','93100000-0000-0000-0000-0000000000a1')->>'amendment_id')$$,'the rapporteur opens an amendment');
select is(pg_temp.start('spelling','تصحيح اسم الطالب في البند الثاني','93100000-0000-0000-0000-0000000000a1')->>'amendment_id',(select v from t193 where k='first'),'opening again with the same key returns the same amendment');
select throws_ok($$select pg_temp.start()$$,'55000',null,'only one amendment may be open');
select is(pg_temp.open_one()->>'status','draft','the amendment starts as a draft');
select is(pg_temp.open_one()->>'content','نص المحضر المعتمد وفيه اسم الطالب أحمد محمد','the draft starts from the official text');

-- Editing.
select lives_ok($$select pg_temp.save('نص المحضر المعتمد وفيه اسم الطالب أحمد محمود')$$,'the rapporteur edits the text');
select throws_ok($$select api_v2.save_minutes_amendment_v2((pg_temp.open_one()->>'id')::uuid,'نص آخر مكتوب للمحضر المعدل الآن','2000-01-01'::timestamptz)$$,'PT409',null,'a stale edit is refused');
select throws_ok($$select pg_temp.save('قصير')$$,'22023',null,'the text cannot be emptied');
select pg_temp.as_user('93100000-0000-0000-0000-000000000013');
select is(pg_temp.amendments()->'open','null'::jsonb,'a member does not see the open draft');
select throws_ok($$select api_v2.save_minutes_amendment_v2((select v::uuid from t193 where k='first'),'نص يكتبه العضو في المحضر المعدل',now())$$,'42501',null,'a member cannot edit the amendment');

-- Signing.
select pg_temp.as_user('93100000-0000-0000-0000-000000000012');
select throws_ok($$select pg_temp.sign(false)$$,'22023',null,'the signer confirms the amendment changes nothing decided');
select lives_ok($$select pg_temp.sign()$$,'the rapporteur signs');
select is(pg_temp.open_one()->>'status','awaiting_signatures','one signature: the amendment waits for the other');
select throws_ok($$select pg_temp.sign()$$,'23514',null,'the rapporteur cannot sign twice');
select is((select final_content_hash from qarar_minutes.meeting_minutes where meeting_id='93100000-0000-0000-0000-000000000081'),(select v from t193 where k='hash'),'the official text is unchanged with one signature');
reset role;
select ok(exists(select 1 from qarar_governance.user_notifications where user_id='93100000-0000-0000-0000-000000000011' and source_id=(select v::uuid from t193 where k='first')),'the chair is notified to sign');
set local role authenticated;

-- An edit after a signature drops it.
select pg_temp.as_user('93100000-0000-0000-0000-000000000011');
select lives_ok($$select pg_temp.save('نص المحضر المعتمد وفيه اسم الطالب أحمد محمود علي')$$,'the chair edits after the rapporteur signed');
select is(pg_temp.open_one()->>'status','draft','the edit returns the amendment to a draft');
select is(pg_temp.open_one()->>'rapporteur_signed_at',null,'the rapporteur signature is dropped');
select lives_ok($$select pg_temp.sign()$$,'the chair signs');
select pg_temp.as_user('93100000-0000-0000-0000-000000000012');
select lives_ok($$select pg_temp.sign()$$,'the rapporteur signs again');

-- Applied.
reset role;
select is((select content_final from qarar_minutes.meeting_minutes where meeting_id='93100000-0000-0000-0000-000000000081'),'نص المحضر المعتمد وفيه اسم الطالب أحمد محمود علي','both signatures apply the amended text');
select isnt((select final_content_hash from qarar_minutes.meeting_minutes where meeting_id='93100000-0000-0000-0000-000000000081'),(select v from t193 where k='hash'),'the official fingerprint follows the amended text');
select is((select status from qarar_minutes.meeting_minutes where meeting_id='93100000-0000-0000-0000-000000000081'),'approved','the minutes stay approved');
select is((select status from qarar_meetings.meetings where id='93100000-0000-0000-0000-000000000081'),'closed','the meeting stays closed');
select is((select string_agg(signed_content_hash||signature_hash, ',' order by user_id) from qarar_minutes.minute_approvals a join qarar_minutes.meeting_minutes mm on mm.id=a.minute_id where mm.meeting_id='93100000-0000-0000-0000-000000000081'),(select v from t193 where k='approvals'),'every attendee signature keeps what it signed');
select is((select content_before_hash from qarar_minutes.minute_amendments where id=(select v::uuid from t193 where k='first')),(select v from t193 where k='hash'),'the amendment keeps the fingerprint of the original');
select ok(exists(select 1 from qarar_audit.audit_logs where entity_id=(select v::uuid from t193 where k='first') and action='minutes.amendment.applied'),'the amendment is audited');
set local role authenticated;
select pg_temp.as_user('93100000-0000-0000-0000-000000000013');
select is(jsonb_array_length(pg_temp.amendments()->'applied'),1,'every reader sees the applied amendment');
select is(pg_temp.amendments()#>>'{applied,0,amendment_no}','1','numbered from one');
select ok(pg_temp.amendments()#>>'{applied,0,chair_name_ar}'='الرئيس' and pg_temp.amendments()#>>'{applied,0,rapporteur_name_ar}'='المقرر','the signers are named');

-- Cancelling a second one leaves the text as it is.
select pg_temp.as_user('93100000-0000-0000-0000-000000000011');
select pg_temp.start('language','تحسين الصياغة اللغوية للفقرة الأولى');
select lives_ok($$select api_v2.cancel_minutes_amendment_v2((pg_temp.open_one()->>'id')::uuid,'لم يعد التعديل لازماً بعد المراجعة',(pg_temp.open_one()->>'updated_at')::timestamptz)$$,'the chair cancels an amendment');
select is(pg_temp.amendments()->'open','null'::jsonb,'nothing is open after cancelling');

select * from finish();
rollback;
