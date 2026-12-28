-- Owner's instruction (28 December 2026): move the academic title typed inside the name to the title field, for the seven
-- active users listed to the owner, so that 20261228010000 does not print it twice and the name is the name alone.
-- Run after migration 20261228010000. The displayed name stays the same person and the same title.
-- Scoped to the seven exact names; idempotent (a moved name no longer matches); each change is audited with the old name.
-- -v dry_run=1 rolls back.
\set ON_ERROR_STOP 1
begin;
create temp table moves(old_name text, label text, new_name text) on commit drop;
insert into moves values
 ('د. رضوان الرباعي','د.','رضوان الرباعي'),
 ('أ. عبدالرحمن الجماعي','أ.','عبدالرحمن الجماعي'),
 ('أ.د/ محمد الشرجبي','أ.د.','محمد الشرجبي'),
 ('أ.د/ صالح باحاج','أ.د.','صالح باحاج'),
 ('م. غمدان الآنسي','م.','غمدان الآنسي'),
 ('د. مهند المتوكل','د.','مهند المتوكل'),
 ('أ/ محمد اللاعي','أ.','محمد اللاعي');
create temp table todo on commit drop as
select u.id, u.organization_id, u.full_name_ar old_name, m.label, m.new_name, t.id title_id
from moves m
join qarar_iam.users u on btrim(regexp_replace(u.full_name_ar, '\s+', ' ', 'g')) = m.old_name and u.status = 'active' and u.academic_title_id is null
left join qarar_iam.academic_titles t on t.organization_id = u.organization_id and t.label_ar = m.label and t.is_active;
do $$ begin
  if exists (select 1 from todo where title_id is null) then raise exception 'a title is missing from the managed list'; end if;
  if exists (select 1 from todo group by old_name having count(*) > 1) then raise exception 'two people share one of the names'; end if;
end $$;
update qarar_iam.users u set full_name_ar = d.new_name, academic_title_id = d.title_id, updated_at = clock_timestamp() from todo d where u.id = d.id;
select count(qarar_audit.append_audit_log(organization_id, 'iam.user.academic_title', 'users', id,
  jsonb_build_object('academic_title_id', title_id, 'full_name_before', old_name, 'full_name_after', new_name, 'source', 'repair 20261228'))::text) as audited from todo;
select d.old_name, qarar_iam.titled_name(d.id) as displayed_now from todo d order by 1;
\if :{?dry_run}
rollback;
\else
commit;
\endif
