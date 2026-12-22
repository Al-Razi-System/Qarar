-- Owner's instruction (22 December 2026): «راجع نص القرار الذي كتبوه وفشل حفظه واحفظه». The graduate council
-- (MTG-2026-000005) wrote each item's decision in the reason box of «تسجيل قرار بالإجماع»; the decisions could not be
-- created because of the duplicate decision number (fixed by 20261222010000). Save, through the system administrator's
-- own permission and the regular contract (api_v1.create_decision_from_voting_round, which audits each one), a decision
-- for every unanimously approved item without one, its text exactly the text the council wrote on that round.
-- Item 4 (TOP-2026-000074) is left out: its text says «يعاد للقسم» although the round was recorded as an approval.
-- Idempotent (an item that has a decision is skipped); -v dry_run=1 rolls back.
\set ON_ERROR_STOP 1
begin;
\set M 'f0b3c81d-7ce5-4034-bbcb-776198b070a5'
select set_config('x.a',(select id::text from qarar_iam.users where email='system.admin@demo.qarar.local'),true) \g /dev/null
select set_config('x.s',coalesce((select id::text from auth.sessions where user_id=current_setting('x.a')::uuid order by updated_at desc nulls last limit 1),''),true) \g /dev/null
create temp table todo on commit drop as select v.id round_id, ai.agenda_order, v.unanimity_reason txt from qarar_voting.voting_rounds v join qarar_meetings.agenda_items ai on ai.id=v.agenda_item_id
 where v.meeting_id=:'M' and v.status='closed' and v.result='approved' and v.resolution_method='chair_unanimous' and ai.agenda_order<>4
 and not exists (select 1 from qarar_decisions.decisions d where d.agenda_item_id=ai.id);
grant select on todo to authenticated;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub',current_setting('x.a'),'role','authenticated','session_id',current_setting('x.s'))::text, true) \g /dev/null
select count(api_v1.create_decision_from_voting_round(round_id, txt, true)) as saved from todo;
reset role;
select ai.agenda_order, d.decision_no, left(d.decision_text,60) from qarar_decisions.decisions d join qarar_meetings.agenda_items ai on ai.id=d.agenda_item_id where d.meeting_id=:'M' order by 1;
\if :{?dry_run}
rollback;
\else
commit;
\endif
