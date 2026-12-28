-- The council chair or rapporteur closes a vote before every eligible member voted, sets a vote for those who did not or leaves them
-- «did not vote», and the closure is kept on the council. Owner decisions 21 December 2026.
begin;
create extension if not exists pgtap;
select plan(25);
insert into public.organizations(id,code,name_ar) values('95100000-0000-0000-0000-000000000001','s195','إغلاق الرئيس للتصويت');
insert into auth.users(id,email) select ('95100000-0000-0000-0000-00000000001'||g)::uuid,'u'||g||'@s195.test' from generate_series(1,5) g;
insert into public.users(id,organization_id,email,full_name_ar) select ('95100000-0000-0000-0000-00000000001'||g)::uuid,'95100000-0000-0000-0000-000000000001','u'||g||'@s195.test',
  (array['رئيس المجلس','مقرر المجلس','العضو الثالث','العضو الرابع','العضو الخامس'])[g] from generate_series(1,5) g;
insert into public.governance_unit_types(id,organization_id,code,name_ar) values('95100000-0000-0000-0000-000000000021','95100000-0000-0000-0000-000000000001','council','مجلس');
insert into public.governance_units(id,organization_id,unit_type_id,code,name_ar) values('95100000-0000-0000-0000-000000000022','95100000-0000-0000-0000-000000000001','95100000-0000-0000-0000-000000000021','c','مجلس الكلية');
delete from public.roles where organization_id='95100000-0000-0000-0000-000000000001' and code in ('council_chair','council_rapporteur','council_member');
insert into public.roles(id,organization_id,code,name_ar,role_scope) values
('95100000-0000-0000-0000-000000000031','95100000-0000-0000-0000-000000000001','council_chair','رئيس','governance_unit'),
('95100000-0000-0000-0000-000000000032','95100000-0000-0000-0000-000000000001','council_rapporteur','مقرر','governance_unit'),
('95100000-0000-0000-0000-000000000033','95100000-0000-0000-0000-000000000001','council_member','عضو','governance_unit');
insert into public.memberships(id,organization_id,user_id,governance_unit_id,role_id) select ('95100000-0000-0000-0000-00000000004'||g)::uuid,'95100000-0000-0000-0000-000000000001',
  ('95100000-0000-0000-0000-00000000001'||g)::uuid,'95100000-0000-0000-0000-000000000022',
  case g when 1 then '95100000-0000-0000-0000-000000000031'::uuid when 2 then '95100000-0000-0000-0000-000000000032'::uuid else '95100000-0000-0000-0000-000000000033'::uuid end from generate_series(1,5) g;
set local session_replication_role=replica;
insert into public.topics(id,organization_id,topic_no,title_ar,current_unit_id,submitted_by_user_id,status) values
('95100000-0000-0000-0000-000000000051','95100000-0000-0000-0000-000000000001','TOP-S195','موضوع','95100000-0000-0000-0000-000000000022','95100000-0000-0000-0000-000000000011','listed');
insert into public.meetings(id,organization_id,meeting_no,governance_unit_id,title_ar,scheduled_date,created_by_user_id,status) values
('95100000-0000-0000-0000-000000000061','95100000-0000-0000-0000-000000000001','MTG-S195','95100000-0000-0000-0000-000000000022','اجتماع',current_date,'95100000-0000-0000-0000-000000000011','in_progress');
insert into public.agenda_items(id,organization_id,meeting_id,topic_id,agenda_order,agenda_status,voting_status) values
('95100000-0000-0000-0000-000000000062','95100000-0000-0000-0000-000000000001','95100000-0000-0000-0000-000000000061','95100000-0000-0000-0000-000000000051',1,'discussed','open');
insert into qarar_voting.voting_rounds(id,organization_id,meeting_id,agenda_item_id,round_number,status,eligible_voter_count,opened_by_user_id) values
('95100000-0000-0000-0000-000000000063','95100000-0000-0000-0000-000000000001','95100000-0000-0000-0000-000000000061','95100000-0000-0000-0000-000000000062',1,'open',5,'95100000-0000-0000-0000-000000000011');
insert into qarar_voting.voting_eligible_members(organization_id,voting_round_id,user_id,membership_id,snapshotted_at)
select '95100000-0000-0000-0000-000000000001','95100000-0000-0000-0000-000000000063',('95100000-0000-0000-0000-00000000001'||g)::uuid,('95100000-0000-0000-0000-00000000004'||g)::uuid,now() from generate_series(1,5) g;
insert into qarar_voting.votes(organization_id,meeting_id,topic_id,user_id,membership_id,vote_value,voting_round_id) values
('95100000-0000-0000-0000-000000000001','95100000-0000-0000-0000-000000000061','95100000-0000-0000-0000-000000000051','95100000-0000-0000-0000-000000000011','95100000-0000-0000-0000-000000000041','approve','95100000-0000-0000-0000-000000000063'),
('95100000-0000-0000-0000-000000000001','95100000-0000-0000-0000-000000000061','95100000-0000-0000-0000-000000000051','95100000-0000-0000-0000-000000000012','95100000-0000-0000-0000-000000000042','reject','95100000-0000-0000-0000-000000000063');
set local session_replication_role=origin;
create function pg_temp.as_user(p uuid) returns void language sql as $$select set_config('request.jwt.claims', json_build_object('sub',p,'role','authenticated')::text, true)$$;
create function pg_temp.close(p_reason text, p_assign jsonb) returns jsonb language sql as $$select api_v2.close_voting_round_by_chair_v2('95100000-0000-0000-0000-000000000063',p_reason,p_assign)$$;
create function pg_temp.set_note() returns text language sql security definer as $$select vote_note from qarar_voting.votes where voting_round_id='95100000-0000-0000-0000-000000000063' and user_id='95100000-0000-0000-0000-000000000013'$$;
-- Closes as the rapporteur, then undoes it, so the chair's journey below starts from the open vote.
create function pg_temp.close_and_undo() returns void language plpgsql as $$begin
  perform pg_temp.close('غادر بعض الأعضاء القاعة','[{"user_id":"95100000-0000-0000-0000-000000000013","vote":"approve"}]');
  raise exception '%', pg_temp.set_note() using errcode='ZZ001';
end$$;
grant execute on all functions in schema pg_temp to authenticated;

select has_function('api_v2','close_voting_round_by_chair_v2',array['uuid','text','jsonb'],'chair close contract exists');
select has_function('api_v2','list_chair_vote_closures_v2',array['uuid'],'council closures read contract exists');
select has_table('qarar_voting','chair_vote_closures','closures are kept');

set local role authenticated;
select pg_temp.as_user('95100000-0000-0000-0000-000000000011');
select throws_ok($$select api_v1.close_voting_round('95100000-0000-0000-0000-000000000063',null)$$,'23514',null,'the ordinary close still waits for every vote');
select pg_temp.as_user('95100000-0000-0000-0000-000000000012');
select throws_ok($$select pg_temp.close_and_undo()$$,'ZZ001','حدّده مقرر المجلس عند إغلاق التصويت قبل اكتمال الأصوات','the rapporteur closes the vote early, and the record names the rapporteur');
select pg_temp.as_user('95100000-0000-0000-0000-000000000013');
select throws_ok($$select pg_temp.close('غادر بعض الأعضاء القاعة','[]')$$,'42501',null,'a member cannot close the vote early');
select pg_temp.as_user('95100000-0000-0000-0000-000000000011');
select throws_ok($$select pg_temp.close('قصير','[]')$$,'22023',null,'a reason is required');
select throws_ok($$select pg_temp.close('غادر بعض الأعضاء القاعة','[{"user_id":"95100000-0000-0000-0000-000000000012","vote":"approve"}]')$$,'22023',null,'a member who voted keeps their own vote');
select throws_ok($$select pg_temp.close('غادر بعض الأعضاء القاعة','[{"user_id":"95100000-0000-0000-0000-000000000013","vote":"maybe"}]')$$,'22023',null,'only approve, reject, abstain or none');
select lives_ok($$select pg_temp.close('غادر بعض الأعضاء القاعة قبل التصويت','[{"user_id":"95100000-0000-0000-0000-000000000013","vote":"approve"},{"user_id":"95100000-0000-0000-0000-000000000014","vote":"abstain"},{"user_id":"95100000-0000-0000-0000-000000000015","vote":"none"}]')$$,'the chair closes the vote early, without a quorum condition');
select throws_ok($$select pg_temp.close('غادر بعض الأعضاء القاعة قبل التصويت','[]')$$,'55000',null,'a closed vote is not closed again');
select is((api_v2.list_chair_vote_closures_v2('95100000-0000-0000-0000-000000000022')->>'count')::int,1,'the chair sees the closure on the council');
select pg_temp.as_user('95100000-0000-0000-0000-000000000012');
select is((api_v2.list_chair_vote_closures_v2('95100000-0000-0000-0000-000000000022')->'items'->0->>'reason'),'غادر بعض الأعضاء القاعة قبل التصويت','the rapporteur reads each closure with its reason');
select pg_temp.as_user('95100000-0000-0000-0000-000000000013');
select throws_ok($$select api_v2.list_chair_vote_closures_v2('95100000-0000-0000-0000-000000000022')$$,'42501',null,'a member does not read the council closures');
reset role;

select is((select status||':'||result from qarar_voting.voting_rounds where id='95100000-0000-0000-0000-000000000063'),'closed:approved','the result counts the votes cast and the chair''s: 2 approve, 1 reject');
select is((select approve_count||'/'||reject_count||'/'||abstain_count from qarar_voting.voting_rounds where id='95100000-0000-0000-0000-000000000063'),'2/1/1','abstain set by the chair counts as abstain');
select is((select count(*)::int from qarar_voting.votes where voting_round_id='95100000-0000-0000-0000-000000000063' and cast_by='chair'),2,'two votes set by the chair');
select is((select assigned_by_user_id from qarar_voting.votes where voting_round_id='95100000-0000-0000-0000-000000000063' and user_id='95100000-0000-0000-0000-000000000013'),'95100000-0000-0000-0000-000000000011'::uuid,'a vote set by the chair names the chair');
select is((select count(*)::int from qarar_voting.votes where voting_round_id='95100000-0000-0000-0000-000000000063' and user_id='95100000-0000-0000-0000-000000000015'),0,'a member left without a vote has no vote');
select is((select cast_by from qarar_voting.votes where voting_round_id='95100000-0000-0000-0000-000000000063' and user_id='95100000-0000-0000-0000-000000000011'),'member','members'' own votes are marked as theirs');
select is((select eligible_count||'/'||self_cast_count from qarar_voting.chair_vote_closures where voting_round_id='95100000-0000-0000-0000-000000000063'),'5/2','the closure keeps who was eligible and who voted themselves');
select is((select jsonb_array_length(missing) from qarar_voting.chair_vote_closures where voting_round_id='95100000-0000-0000-0000-000000000063'),3,'the closure names each member who did not vote');
select is((select m->>'assigned' from qarar_voting.chair_vote_closures c, jsonb_array_elements(c.missing) m where m->>'user_id'='95100000-0000-0000-0000-000000000015'),'none','and what the chair set for each');
select is((select governance_unit_id from qarar_voting.chair_vote_closures where voting_round_id='95100000-0000-0000-0000-000000000063'),'95100000-0000-0000-0000-000000000022'::uuid,'the closure belongs to the council');
select is((select count(*)::int from qarar_audit.audit_logs where entity_id='95100000-0000-0000-0000-000000000063' and action='voting.chair_closed_early'),1,'the closure is audited');
select * from finish();
rollback;
