-- Registers the reviewed cross-module reads of the academic titles table (20261214010000): the minutes print «title + name»,
-- and the meetings module reads the titles beside the people it lists.
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
begin;
insert into qarar_architecture.module_table_read_allowlist(source_module, target_schema, table_name, rationale) values
  ('minutes', 'qarar_iam', 'academic_titles', 'Print the academic title before an attendee''s name in the minutes'),
  ('meetings', 'qarar_iam', 'academic_titles', 'Show the academic title beside meeting participants')
on conflict do nothing;
commit;
