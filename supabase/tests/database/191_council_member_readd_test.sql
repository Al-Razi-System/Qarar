-- Adding a member whose own membership of the same role was disabled, or ended today, reactivates or follows it
-- instead of failing on the overlap; an active overlapping membership is still refused.
-- Impact map: docs/engineering/impact/MINUTES_WORDING_AND_LEADER_REAPPOINTMENT_20261212_AR.md
begin;
create extension if not exists pgtap;
select plan(9);
insert into public.organizations(id,code,name_ar) values('91100000-0000-0000-0000-000000000001','s191','إعادة إضافة العضو');
insert into auth.users(id,email) values
('91100000-0000-0000-0000-000000000011','admin@s191.test'),('91100000-0000-0000-0000-000000000012','dean@s191.test'),
('91100000-0000-0000-0000-000000000013','ended@s191.test'),('91100000-0000-0000-0000-000000000014','active@s191.test');
insert into public.users(id,organization_id,email,full_name_ar) values
('91100000-0000-0000-0000-000000000011','91100000-0000-0000-0000-000000000001','admin@s191.test','المدير'),
('91100000-0000-0000-0000-000000000012','91100000-0000-0000-0000-000000000001','dean@s191.test','العميد'),
('91100000-0000-0000-0000-000000000013','91100000-0000-0000-0000-000000000001','ended@s191.test','عضو منتهي'),
('91100000-0000-0000-0000-000000000014','91100000-0000-0000-0000-000000000001','active@s191.test','عضو فعال');
update qarar_iam.users set is_system_admin=true where id='91100000-0000-0000-0000-000000000011';
insert into public.governance_unit_types(id,organization_id,code,name_ar) values('91100000-0000-0000-0000-000000000021','91100000-0000-0000-0000-000000000001','council','مجلس');
update qarar_core.governance_unit_types set is_council_type=true where id='91100000-0000-0000-0000-000000000021';
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values('91100000-0000-0000-0000-000000000022','91100000-0000-0000-0000-000000000001','91100000-0000-0000-0000-000000000021','faculty','مجلس الكلية');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values('91100000-0000-0000-0000-000000000033','91100000-0000-0000-0000-000000000001','s191_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id,start_date,end_date,membership_status) values
('91100000-0000-0000-0000-000000000061','91100000-0000-0000-0000-000000000001','91100000-0000-0000-0000-000000000012','91100000-0000-0000-0000-000000000022','91100000-0000-0000-0000-000000000033',current_date-100,current_date+365,'inactive'),
('91100000-0000-0000-0000-000000000062','91100000-0000-0000-0000-000000000001','91100000-0000-0000-0000-000000000013','91100000-0000-0000-0000-000000000022','91100000-0000-0000-0000-000000000033',current_date-100,current_date,'ended'),
('91100000-0000-0000-0000-000000000063','91100000-0000-0000-0000-000000000001','91100000-0000-0000-0000-000000000014','91100000-0000-0000-0000-000000000022','91100000-0000-0000-0000-000000000033',current_date-100,null,'active');
set local role authenticated;
set local "request.jwt.claims"='{"sub":"91100000-0000-0000-0000-000000000012","role":"authenticated"}';
select throws_ok($$select api_v1.admin_add_council_member('91100000-0000-0000-0000-000000000022','91100000-0000-0000-0000-000000000012','91100000-0000-0000-0000-000000000033','عضو مجلس',current_date,null)$$,
  '42501',null,'a member cannot add members');
set local "request.jwt.claims"='{"sub":"91100000-0000-0000-0000-000000000011","role":"authenticated"}';
select is(api_v1.admin_add_council_member('91100000-0000-0000-0000-000000000022','91100000-0000-0000-0000-000000000012','91100000-0000-0000-0000-000000000033','عضو مجلس',current_date,null)->>'id',
  '91100000-0000-0000-0000-000000000061','the disabled membership is reactivated rather than duplicated');
select lives_ok($$select api_v1.admin_add_council_member('91100000-0000-0000-0000-000000000022','91100000-0000-0000-0000-000000000013','91100000-0000-0000-0000-000000000033','عضو مجلس',current_date,null)$$,
  'a member whose membership ended today is added again today');
select throws_ok($$select api_v1.admin_add_council_member('91100000-0000-0000-0000-000000000022','91100000-0000-0000-0000-000000000014','91100000-0000-0000-0000-000000000033','عضو مجلس',current_date,null)$$,
  '23P01',null,'an active overlapping membership is still refused');
reset role;
select is((select membership_status from qarar_iam.memberships where id='91100000-0000-0000-0000-000000000061'),'active','the reactivated membership is active');
select is((select end_date from qarar_iam.memberships where id='91100000-0000-0000-0000-000000000061'),null::date,'with the period the admin chose: open-ended');
select is((select count(*)::int from qarar_iam.memberships where user_id='91100000-0000-0000-0000-000000000012' and governance_unit_id='91100000-0000-0000-0000-000000000022'),1,'still one membership row for the dean');
select is((select end_date from qarar_iam.memberships where id='91100000-0000-0000-0000-000000000062'),current_date-1,'the ended period closes the day before the new one');
select is((select count(*)::int from qarar_iam.memberships where user_id='91100000-0000-0000-0000-000000000013' and membership_status='active' and start_date=current_date),1,'the new period starts today');
select * from finish();
rollback;
