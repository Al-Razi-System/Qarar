-- Meeting eligibility follows the membership period at the meeting date, not its current lifecycle label.
-- Impact map: docs/engineering/impact/HISTORICAL_MEETING_MEMBERSHIP_READINESS_AR.md
begin;
create extension if not exists pgtap;
select plan(5);

insert into public.organizations(id,code,name_ar) values
('be000000-0000-0000-0000-000000000001','s165','Historical meeting readiness');
insert into auth.users(id,email) values
('be000000-0000-0000-0000-000000000011','admin@s165.test'),
('be000000-0000-0000-0000-000000000012','chair@s165.test'),
('be000000-0000-0000-0000-000000000013','rapporteur@s165.test'),
('be000000-0000-0000-0000-000000000014','member@s165.test');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('be000000-0000-0000-0000-000000000011','be000000-0000-0000-0000-000000000001','admin@s165.test','مدير الاختبار',true),
('be000000-0000-0000-0000-000000000012','be000000-0000-0000-0000-000000000001','chair@s165.test','الرئيس التاريخي',false),
('be000000-0000-0000-0000-000000000013','be000000-0000-0000-0000-000000000001','rapporteur@s165.test','المقرر التاريخي',false),
('be000000-0000-0000-0000-000000000014','be000000-0000-0000-0000-000000000001','member@s165.test','العضو التاريخي',false);
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('be000000-0000-0000-0000-000000000021','be000000-0000-0000-0000-000000000001','s165_council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('be000000-0000-0000-0000-000000000022','be000000-0000-0000-0000-000000000001','be000000-0000-0000-0000-000000000021','s165_unit','مجلس تاريخي');
insert into public.roles(organization_id,code,name_ar,role_scope)
values('be000000-0000-0000-0000-000000000001','council_member','عضو المجلس','governance_unit')
on conflict(organization_id,code) do nothing;
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id,membership_status,start_date,end_date)
select membership_id,'be000000-0000-0000-0000-000000000001',user_id,
       'be000000-0000-0000-0000-000000000022',r.id,'ended','2026-10-01','2026-10-20'
from (values
 ('be000000-0000-0000-0000-000000000031'::uuid,'be000000-0000-0000-0000-000000000012'::uuid,'council_chair'),
 ('be000000-0000-0000-0000-000000000032'::uuid,'be000000-0000-0000-0000-000000000013'::uuid,'council_rapporteur'),
 ('be000000-0000-0000-0000-000000000033'::uuid,'be000000-0000-0000-0000-000000000014'::uuid,'council_member')
) v(membership_id,user_id,role_code)
join public.roles r on r.organization_id='be000000-0000-0000-0000-000000000001' and r.code=v.role_code;
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('be000000-0000-0000-0000-000000000041','be000000-0000-0000-0000-000000000001','TOP-S165','موضوع تاريخي','be000000-0000-0000-0000-000000000022','be000000-0000-0000-0000-000000000011','approved');
insert into qarar_meetings.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,start_time,end_time,status,created_by_user_id,schedule_date_confirmed) values
('be000000-0000-0000-0000-000000000051','be000000-0000-0000-0000-000000000001','MTG-S165','be000000-0000-0000-0000-000000000022','اجتماع تاريخي','2026-10-10','10:00','11:00','scheduled','be000000-0000-0000-0000-000000000011',true);
insert into qarar_meetings.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order) values
('be000000-0000-0000-0000-000000000061','be000000-0000-0000-0000-000000000001','be000000-0000-0000-0000-000000000051','be000000-0000-0000-0000-000000000041',1);

select set_config('request.jwt.claims','{"sub":"be000000-0000-0000-0000-000000000011","role":"authenticated"}',true);
select ok((api_v1.get_meeting_readiness('be000000-0000-0000-0000-000000000051')->>'ready')::boolean,
  'historically effective ended memberships satisfy meeting readiness');
select ok((select (item->>'complete')::boolean from jsonb_array_elements(api_v1.get_meeting_readiness('be000000-0000-0000-0000-000000000051')->'checks') item where item->>'code'='chair'),
  'historical chair is complete');
select ok((select (item->>'complete')::boolean from jsonb_array_elements(api_v1.get_meeting_readiness('be000000-0000-0000-0000-000000000051')->'checks') item where item->>'code'='rapporteur'),
  'historical rapporteur is complete');
select is((api_v1.send_meeting_invitations('be000000-0000-0000-0000-000000000051',(select updated_at from qarar_meetings.meetings where id='be000000-0000-0000-0000-000000000051'))->>'queued')::integer,3,
  'invitations include every historically effective member');
select lives_ok($$update qarar_meetings.meetings set status='ready_to_start' where id='be000000-0000-0000-0000-000000000051'$$,
  'database guard permits readiness with historically effective leadership');

select * from finish();
rollback;
