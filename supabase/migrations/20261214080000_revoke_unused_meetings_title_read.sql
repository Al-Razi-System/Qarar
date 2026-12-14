-- The meetings module never reads the academic titles (only the minutes print them), so its read grant from 20261214010000
-- and the allowlist row of 20261214070000 are withdrawn: least privilege.
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
begin;
revoke select on qarar_iam.academic_titles from qarar_meetings_executor;
delete from qarar_architecture.module_table_read_allowlist
 where source_module = 'meetings' and target_schema = 'qarar_iam' and table_name = 'academic_titles';
commit;
