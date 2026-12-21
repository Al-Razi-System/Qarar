-- Owner's decision (21 December 2026, night), production, جامعة الرازي: the graduate council meets on 22/12 and the
-- College of Administrative Sciences meeting MTG-2026-000004 has been open for days, so «أخرجها من الكلية الآن، الاجتماع
-- غداً ولا ينتظر». The college already decided these items in its minutes no. (7) of 17/12/2026, which the graduate
-- council's minutes no. (7) cite; only the system has not recorded it.
-- For the 14 topics on MTG-2026-000004 whose next stage is «مجلس الدراسات العليا والبحث العلمي»:
--   1. the agenda item is removed (same statements and audit event as qarar_meetings.remove_agenda_item, which refuses
--      while the meeting is in progress) — only items not yet discussed, voted or decided;
--   2. the college stage is completed the way an automatic «استكمال المسار» completes it (apply_prior_route_approval),
--      citing the college minutes no. (7), and the graduate council stage is opened;
--   3. each move is audited as 'governance.prior_route.auto_approved' with source 'removed_from_open_meeting', so the
--      reports that count automatic completions include them.
-- Topics whose route ends at the college (TOP-2026-000017/18/19) and the college's own items stay on the agenda.
-- Idempotent; -v dry_run=1 rolls back.
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
\set R '00000000-0000-0000-0000-000000000001'
select id as admin_id from qarar_iam.users where organization_id=:'R' and email='system.admin@demo.qarar.local' \gset
select id as meeting_id from qarar_meetings.meetings where organization_id=:'R' and meeting_no='MTG-2026-000004' \gset
select id as grad_id from qarar_core.governance_units where organization_id=:'R' and name_ar='مجلس الدراسات العليا والبحث العلمي' \gset
select set_config('request.jwt.claims', json_build_object('sub',:'admin_id','role','authenticated')::text, true) \gset ignore_

create temp table moving on commit drop as
select ai.id agenda_item_id, ai.agenda_status, ai.voting_status, t.id topic_id, t.topic_no, wi.id instance_id,
       college.id college_step, grad.id grad_step
from qarar_meetings.agenda_items ai
join qarar_topics.topics t on t.id=ai.topic_id and t.organization_id=ai.organization_id
join qarar_governance.workflow_instances wi on wi.topic_id=t.id
join qarar_governance.workflow_instance_steps college on college.workflow_instance_id=wi.id and college.id=t.current_workflow_step_id and college.status='active'
join qarar_governance.workflow_instance_steps grad on grad.workflow_instance_id=wi.id and grad.sequence_no=college.sequence_no+1 and grad.status='pending'
where ai.meeting_id=:'meeting_id' and grad.assigned_unit_id=:'grad_id';

do $$
begin
  if exists (select 1 from moving where agenda_status not in ('pending') or voting_status <> 'not_started') then
    raise exception 'an item to move was already discussed or voted on: %', (select string_agg(topic_no,',') from moving where agenda_status<>'pending' or voting_status<>'not_started'); end if;
  if exists (select 1 from moving m where exists (select 1 from qarar_voting.voting_rounds v where v.agenda_item_id=m.agenda_item_id)
      or exists (select 1 from qarar_decisions.decisions d where d.agenda_item_id=m.agenda_item_id)
      or exists (select 1 from qarar_meetings.agenda_item_referrals r where r.agenda_item_id=m.agenda_item_id)
      or exists (select 1 from qarar_meetings.meeting_assignments a where a.agenda_item_id=m.agenda_item_id)) then
    raise exception 'an item to move has votes, a decision, a referral or an assignment'; end if;
end $$;

\echo '== topics moving'
select topic_no from moving order by topic_no;

delete from qarar_meetings.agenda_item_timers where agenda_item_id in (select agenda_item_id from moving);
delete from qarar_meetings.agenda_item_download_settings where agenda_item_id in (select agenda_item_id from moving);
delete from qarar_meetings.agenda_items where id in (select agenda_item_id from moving);
-- Renumber what stays, keeping its order (as remove_agenda_item does).
update qarar_meetings.agenda_items set agenda_order=agenda_order+1000 where meeting_id=:'meeting_id';
with ordered as (select id, row_number() over (order by agenda_order, id)::int n from qarar_meetings.agenda_items where meeting_id=:'meeting_id')
update qarar_meetings.agenda_items ai set agenda_order=o.n from ordered o where ai.id=o.id;
update qarar_meetings.meetings set updated_at=now() where id=:'meeting_id';
select count(qarar_audit.append_audit_log(:'R','agenda.item.remove','agenda_items',agenda_item_id,
  jsonb_build_object('meeting_id',:'meeting_id','topic_id',topic_id,'reason','قرار مالك النظام: أُخرج من اجتماع الكلية المفتوح لينظره مجلس الدراسات العليا في 22/12/2026؛ قرار الكلية ورد في محضرها رقم (7) بتاريخ 17/12/2026'))) from moving \gset ignore_

update qarar_governance.workflow_instance_steps s set status='completed', acted_by_user_id=:'admin_id', acted_at=clock_timestamp(),
  outcome_code='approved', updated_at=clock_timestamp(),
  comment='مرحلة منفذة خارج النظام ومعتمدة: قرار مجلس كلية العلوم الإدارية والإنسانية في محضره رقم (7) بتاريخ 17/12/2026م كما ورد في محضر مجلس الدراسات العليا رقم (7) بتاريخ 22/12/2026م؛ أُخرج الموضوع من الاجتماع MTG-2026-000004 بقرار مالك النظام.',
  snapshot=s.snapshot||jsonb_build_object('completion_source','prior_external_meeting','approval_mode','automatic','meeting_date','2026-12-17',
    'meeting_reference','محضر اجتماع مجلس كلية العلوم الإدارية والإنسانية رقم (7) بتاريخ 17/12/2026م','decision_type','recommended',
    'removed_from_meeting','MTG-2026-000004')
from moving m where s.id=m.college_step;
update qarar_governance.workflow_instance_steps s set status='active', opened_at=clock_timestamp(), updated_at=clock_timestamp()
from moving m where s.id=m.grad_step;
update qarar_governance.workflow_instances wi set status='active', current_step_id=m.grad_step, updated_at=clock_timestamp()
from moving m where wi.id=m.instance_id;
update qarar_governance.topic_governance_mappings g set routing_status='routing_ready',
  snapshot=g.snapshot||jsonb_build_object('prior_route_status','approved','prior_route_approved_at',clock_timestamp(),'prior_route_approval_mode','automatic')
from moving m where g.topic_id=m.topic_id and g.organization_id=:'R';
update qarar_topics.topics t set routing_status='routing_ready', current_workflow_step_id=m.grad_step, current_unit_id=:'grad_id', updated_at=clock_timestamp()
from moving m where t.id=m.topic_id;
select count(qarar_audit.append_audit_log(:'R','governance.prior_route.auto_approved','topics',topic_id,
  jsonb_build_object('topic_id',topic_id,'source','removed_from_open_meeting','meeting_id',:'meeting_id','next_step_id',grad_step,
    'policy','review_not_required','evidence','محضر مجلس الكلية رقم (7) بتاريخ 17/12/2026م'))) from moving \gset ignore_

\echo '== after'
select t.topic_no, g.name_ar from qarar_topics.topics t join qarar_core.governance_units g on g.id=t.current_unit_id where t.id in (select topic_id from moving) order by 1;
select agenda_order, (select topic_no from qarar_topics.topics where id=topic_id) from qarar_meetings.agenda_items where meeting_id=:'meeting_id' order by 1;
\if :{?dry_run}
rollback;
\echo 'dry run: rolled back'
\else
commit;
\echo 'committed'
\endif
