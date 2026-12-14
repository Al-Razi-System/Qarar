-- Restores two contracts that drifted in a shared database (both stated by earlier migrations, both checked by tests):
-- 1. The voting results compatibility view was withdrawn from client roles in 20260816010000; recreating it under Supabase's
--    default privileges handed SELECT back to anon and authenticated. Only the controlled service path reads it; no client does.
-- 2. The council reference documents that it grants no authority (20260729070000); the comment was lost. Text only, no contract change.
begin;
revoke all on public.voting_results_view from anon, authenticated;
comment on function api_v1.get_available_councils(text,uuid,uuid,uuid,integer,integer) is
'مرجع مؤسسي للمجالس الفعالة؛ لا يمنح صلاحية على العملية أو الكيان المستهلك.';
commit;
