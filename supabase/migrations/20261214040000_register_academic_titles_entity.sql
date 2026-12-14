-- Registers the academic titles table (20261214010000) with its module, as the modular-architecture contract requires.
-- Impact map: docs/engineering/impact/MEETING_EMERGING_TOPICS_TITLES_ORDER_AR.md
begin;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('academic_titles', 'iam', false)
on conflict do nothing;
commit;
