-- DEVELOPMENT DATABASE ONLY. Owner's instruction (28 December 2026): return the university council's trial meeting
-- MTG-2026-000007, in session, to the voting stage. Items 1-3 were settled by the chair's unanimity; two had a decision.
-- Their rounds and decisions are taken back and their topics' workflow steps reopened, so each item again waits for its
-- vote. Attendance, quorum, opening items, discussion notes and the untouched items 4-12 stay as they are.
-- Refuses if anything was built on the decisions. Idempotent; audited. -v dry_run=1 rolls back; -v R=… -v M=… rehearse it on a temporary organisation.
\set ON_ERROR_STOP 1
begin;
\if :{?M}
\else
\set R '00000000-0000-0000-0000-000000000001'
\set M '4222332e-4ec8-411a-937e-918e9be49efc'
\endif
create temp table target on commit drop as select :'M'::uuid id;
select id from qarar_meetings.meetings where id=:'M' and organization_id=:'R' for update;
create temp table r on commit drop as
  select v.*, a.topic_id, s.workflow_instance_id from qarar_voting.voting_rounds v
  join qarar_meetings.agenda_items a on a.id=v.agenda_item_id
  join qarar_governance.workflow_instance_steps s on s.id=v.workflow_instance_step_id
  where v.meeting_id=:'M' and v.organization_id=:'R';
create temp table d on commit drop as select * from qarar_decisions.decisions where meeting_id=:'M' and organization_id=:'R';
do $$ begin
  if (select status from qarar_meetings.meetings where id=(select id from target)) <> 'in_progress' then raise exception 'the meeting is no longer in session'; end if;
  if (select count(*) from r) <> (select count(*) from qarar_voting.voting_rounds where meeting_id=(select id from target)) then raise exception 'a round without a workflow step'; end if;
  if exists (select 1 from r where status<>'closed' or result<>'approved' or resolution_method is distinct from 'chair_unanimous') then raise exception 'a round of another kind: inspect first'; end if;
  if exists (select 1 from r join qarar_governance.workflow_instance_steps s on s.id=r.workflow_instance_step_id where s.action_idempotency_key is distinct from r.id::text::uuid or s.status<>'completed')
    or exists (select 1 from r join qarar_governance.workflow_instances i on i.id=r.workflow_instance_id where i.status<>'completed') then raise exception 'a topic moved on after its vote: inspect first'; end if;
  if exists (select 1 from d where decision_status<>'ready_for_approval') or exists (select 1 from qarar_meetings.meeting_assignments where meeting_id=(select id from target)) then raise exception 'something was built on the decisions: inspect first'; end if;
end $$;
select count(qarar_audit.append_audit_log(:'R','decisions.remove','decisions',d.id,
  jsonb_build_object('meeting_id',:'M','decision_no',decision_no,'previous_text',decision_text,'reason','إرجاع الاجتماع التجريبي لمرحلة التصويت بطلب مالك النظام'))) decisions_removed from d;
insert into qarar_decisions.removed_decisions(decision_id,organization_id,decision_no,meeting_id,agenda_item_id,decision_text,removed_by_user_id)
  select id,organization_id,decision_no,meeting_id,agenda_item_id,decision_text,issued_by_user_id from d;
delete from qarar_decisions.decision_status_history where decision_id in (select id from d);
delete from qarar_decisions.decisions where id in (select id from d);
select count(qarar_audit.append_audit_log(:'R','voting.returned_to_vote','voting_rounds',r.id,
  to_jsonb(r)||jsonb_build_object('reason','إرجاع الاجتماع التجريبي لمرحلة التصويت بطلب مالك النظام'))) rounds_removed from r;
update qarar_governance.workflow_instance_steps set status='active',acted_by_user_id=null,acted_at=null,outcome_code=null,comment=null,action_idempotency_key=null,action_version=0
  where id in (select workflow_instance_step_id from r);
update qarar_governance.workflow_instances i set status='active',current_step_id=r.workflow_instance_step_id,completed_at=null from r where i.id=r.workflow_instance_id;
update qarar_topics.topics t set current_workflow_step_id=r.workflow_instance_step_id from r where t.id=r.topic_id;
delete from qarar_voting.voting_eligible_members where voting_round_id in (select id from r);
delete from qarar_voting.voting_rounds where id in (select id from r);
update qarar_meetings.agenda_items set voting_status='not_started',voting_result='pending' where id in (select agenda_item_id from r);
select a.agenda_order,a.agenda_status,a.voting_status,a.voting_result,i.status workflow,t.current_workflow_step_id=i.current_step_id step_ok,
  (select count(*) from qarar_voting.voting_rounds v where v.agenda_item_id=a.id) rounds,(select count(*) from qarar_decisions.decisions x where x.agenda_item_id=a.id) decisions,left(t.title_ar,45) title
  from qarar_meetings.agenda_items a join qarar_topics.topics t on t.id=a.topic_id left join qarar_governance.workflow_instances i on i.id=t.workflow_instance_id
  where a.meeting_id=:'M' order by 1;
\if :{?dry_run}
rollback;
\else
commit;
\endif
