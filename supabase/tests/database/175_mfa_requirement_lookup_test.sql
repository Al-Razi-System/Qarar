-- The MFA requirement lookup answers what the server derived from the full access context: a system
-- administrator, an iam.* permission or a break-glass role requires MFA; an ordinary member does not.
-- Impact map: docs/engineering/impact/MEETING_ROOM_REQUEST_LOAD_AR.md
begin;
create extension if not exists pgtap;
select plan(6);
insert into public.organizations(id,code,name_ar) values('75000000-0000-0000-0000-000000000001','s175','التحقق الثنائي');
insert into auth.users(id,email) values
('75000000-0000-0000-0000-000000000011','member@s175.test'),
('75000000-0000-0000-0000-000000000012','iam@s175.test'),
('75000000-0000-0000-0000-000000000013','admin@s175.test'),
('75000000-0000-0000-0000-000000000014','glass@s175.test'),
('75000000-0000-0000-0000-000000000015','ended@s175.test');
insert into public.users(id,organization_id,email,full_name_ar,is_system_admin) values
('75000000-0000-0000-0000-000000000011','75000000-0000-0000-0000-000000000001','member@s175.test','عضو',false),
('75000000-0000-0000-0000-000000000012','75000000-0000-0000-0000-000000000001','iam@s175.test','مدير الهويات',false),
('75000000-0000-0000-0000-000000000013','75000000-0000-0000-0000-000000000001','admin@s175.test','مسؤول النظام',true),
('75000000-0000-0000-0000-000000000014','75000000-0000-0000-0000-000000000001','glass@s175.test','طوارئ',false),
('75000000-0000-0000-0000-000000000015','75000000-0000-0000-0000-000000000001','ended@s175.test','عضوية منتهية',false);
insert into public.governance_unit_types(id,organization_id,code,name_ar) values
('75000000-0000-0000-0000-000000000021','75000000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values
('75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000021','main','المجلس');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('75000000-0000-0000-0000-000000000031','75000000-0000-0000-0000-000000000001','s175_member','عضو','governance_unit'),
('75000000-0000-0000-0000-000000000032','75000000-0000-0000-0000-000000000001','s175_iam','هويات','organization'),
('75000000-0000-0000-0000-000000000033','75000000-0000-0000-0000-000000000001','break_glass_s175','طوارئ','governance_unit');
insert into public.permissions(id,organization_id,code,module,action,context_scope,name_ar) values
('75000000-0000-0000-0000-000000000041','75000000-0000-0000-0000-000000000001','topics.create','topics','create','governance_unit','إنشاء'),
('75000000-0000-0000-0000-000000000042','75000000-0000-0000-0000-000000000001','iam.users.manage','iam','manage','organization','إدارة المستخدمين')
on conflict (organization_id,code) do nothing;
insert into public.role_permissions(organization_id,role_id,permission_id)
select '75000000-0000-0000-0000-000000000001',r,p.id from public.permissions p,
  (values ('75000000-0000-0000-0000-000000000031'::uuid,'topics.create'),('75000000-0000-0000-0000-000000000032'::uuid,'iam.users.manage')) v(r,c)
where p.organization_id='75000000-0000-0000-0000-000000000001' and p.code=v.c;
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date,end_date) values
('75000000-0000-0000-0000-000000000061','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000011','75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000031',current_date-10,null),
('75000000-0000-0000-0000-000000000062','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000012','75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000032',current_date-10,null),
('75000000-0000-0000-0000-000000000063','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000014','75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000033',current_date-10,null),
('75000000-0000-0000-0000-000000000064','75000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000015','75000000-0000-0000-0000-000000000022','75000000-0000-0000-0000-000000000032',current_date-10,current_date-1);

create function pg_temp.requires(p_user uuid) returns boolean language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub',p_user,'role','authenticated')::text, true);
  return (api_v2.get_my_mfa_requirement_v2()->>'requires_mfa')::boolean;
end $$;
grant execute on function pg_temp.requires(uuid) to authenticated;
set local role authenticated;
select is(pg_temp.requires('75000000-0000-0000-0000-000000000011'),false,'an ordinary member does not need MFA');
select is(pg_temp.requires('75000000-0000-0000-0000-000000000012'),true,'an iam.* permission requires MFA');
select is(pg_temp.requires('75000000-0000-0000-0000-000000000013'),true,'a system administrator requires MFA');
select is(pg_temp.requires('75000000-0000-0000-0000-000000000014'),true,'a break-glass role requires MFA');
select is(pg_temp.requires('75000000-0000-0000-0000-000000000015'),false,'an ended membership grants no iam.* permission');
select is(pg_temp.requires('75000000-0000-0000-0000-000000000099'),false,'an unknown caller gets the same answer as an empty access context');
select * from finish();
rollback;
