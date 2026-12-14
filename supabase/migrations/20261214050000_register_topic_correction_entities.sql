-- Registers the two tables of "return a topic for correction" (20261213010000) with the governance module,
-- as the modular-architecture contract requires. That migration created them without registering them.
-- Impact map: docs/engineering/impact/TOPIC_RETURN_FOR_CORRECTION_20261213_AR.md
begin;
insert into qarar_architecture.entity_registry(entity_name, module_code, legacy_public_view)
values ('topic_versions', 'governance', false),
       ('topic_return_corrections', 'governance', false)
on conflict do nothing;
commit;
