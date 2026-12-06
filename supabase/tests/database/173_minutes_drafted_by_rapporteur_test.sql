-- The council's chair and its contextual rapporteur draft, save and submit the minutes; the rapporteur's
-- role holds no meetings.manage. A council member who is neither may not.
-- Owner decision: 1 December 2026. Impact map: docs/engineering/impact/MINUTES_DRAFTED_BY_CHAIR_OR_RAPPORTEUR_AR.md
begin;
create extension if not exists pgtap;
select plan(8);
insert into public.organizations(id,code,name_ar) values('73000000-0000-0000-0000-000000000001','s173','محضر المقرر');
insert into auth.users(id,email) values
('73000000-0000-0000-0000-000000000011','chair@s173.test'),
('73000000-0000-0000-0000-000000000012','rapporteur@s173.test'),
('73000000-0000-0000-0000-000000000013','member@s173.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('73000000-0000-0000-0000-000000000011','73000000-0000-0000-0000-000000000001','chair@s173.test','الرئيس'),
('73000000-0000-0000-0000-000000000012','73000000-0000-0000-0000-000000000001','rapporteur@s173.test','المقرر'),
('73000000-0000-0000-0000-000000000013','73000000-0000-0000-0000-000000000001','member@s173.test','العضو');
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('73000000-0000-0000-0000-000000000021','73000000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('73000000-0000-0000-0000-000000000022','73000000-0000-0000-0000-000000000001','73000000-0000-0000-0000-000000000021','main','المجلس');
update qarar_core.governance_units set minute_approval_rule='chair_and_rapporteur' where id='73000000-0000-0000-0000-000000000022';
delete from public.roles where organization_id='73000000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('73000000-0000-0000-0000-000000000031','73000000-0000-0000-0000-000000000001','council_chair','الرئيس','governance_unit'),
('73000000-0000-0000-0000-000000000032','73000000-0000-0000-0000-000000000001','council_rapporteur','المقرر','governance_unit'),
('73000000-0000-0000-0000-000000000033','73000000-0000-0000-0000-000000000001','s173_member','عضو','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('73000000-0000-0000-0000-000000000041','73000000-0000-0000-0000-000000000001','meetings.manage','meetings','manage','governance_unit','إدارة الاجتماع')
on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '73000000-0000-0000-0000-000000000001','73000000-0000-0000-0000-000000000031',id
from public.permissions where organization_id='73000000-0000-0000-0000-000000000001' and code='meetings.manage';
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) values
('73000000-0000-0000-0000-000000000061','73000000-0000-0000-0000-000000000001','73000000-0000-0000-0000-000000000011','73000000-0000-0000-0000-000000000022','73000000-0000-0000-0000-000000000031'),
('73000000-0000-0000-0000-000000000062','73000000-0000-0000-0000-000000000001','73000000-0000-0000-0000-000000000012','73000000-0000-0000-0000-000000000022','73000000-0000-0000-0000-000000000032'),
('73000000-0000-0000-0000-000000000063','73000000-0000-0000-0000-000000000001','73000000-0000-0000-0000-000000000013','73000000-0000-0000-0000-000000000022','73000000-0000-0000-0000-000000000033');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('73000000-0000-0000-0000-000000000081','73000000-0000-0000-0000-000000000001','M173','73000000-0000-0000-0000-000000000022','اجتماع المحضر',current_date,'73000000-0000-0000-0000-000000000011','waiting_for_minutes');

set local role authenticated;
set local "request.jwt.claims"='{"sub":"73000000-0000-0000-0000-000000000013","role":"authenticated"}';
select throws_ok($$select api_v1.generate_meeting_minutes_draft('73000000-0000-0000-0000-000000000081')$$,'42501',null,'a member does not generate the minutes draft');
select throws_ok($$select api_v1.save_meeting_minutes_draft('73000000-0000-0000-0000-000000000081','نص محضر يكفي لاجتياز الحد الأدنى للطول')$$,'42501',null,'a member does not save the minutes draft');
select throws_ok($$select api_v1.submit_meeting_minutes('73000000-0000-0000-0000-000000000081','نص محضر يكفي لاجتياز الحد الأدنى للطول',null)$$,'42501',null,'a member does not submit the minutes');

set local "request.jwt.claims"='{"sub":"73000000-0000-0000-0000-000000000012","role":"authenticated"}';
select is((api_v1.get_meeting_minutes('73000000-0000-0000-0000-000000000081')->>'viewer_can_edit')::boolean,true,'the minutes screen lets the rapporteur edit');
select lives_ok($$select api_v1.generate_meeting_minutes_draft('73000000-0000-0000-0000-000000000081')$$,'the rapporteur generates the minutes draft');
select lives_ok($$select api_v1.save_meeting_minutes_draft('73000000-0000-0000-0000-000000000081','نص محضر يكفي لاجتياز الحد الأدنى للطول')$$,'the rapporteur saves the minutes draft');
select lives_ok($$select api_v1.submit_meeting_minutes('73000000-0000-0000-0000-000000000081','نص محضر يكفي لاجتياز الحد الأدنى للطول',(api_v1.get_meeting_minutes('73000000-0000-0000-0000-000000000081')->>'updated_at')::timestamptz)$$,'the rapporteur submits the minutes for approval');

set local "request.jwt.claims"='{"sub":"73000000-0000-0000-0000-000000000011","role":"authenticated"}';
select is((api_v1.get_meeting_minutes('73000000-0000-0000-0000-000000000081')->>'status'),'ready_for_approval','the chair sees the minutes sent for approval');
select * from finish();
rollback;
