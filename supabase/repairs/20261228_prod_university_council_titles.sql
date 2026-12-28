-- Owner's instruction (28 December 2026): record the academic titles of the university council's members from the council's
-- own minutes no. 3 (27 July 2026), before today's invitations are sent again. Only members without a title are touched:
-- يحيى الاشموري (أ.م.د.) and فوز أبو الغيث (د.) keep what the administrator recorded on 20 December. عبدالجليل غالب is left
-- out because the minutes name «عبد الجليل درهم». Idempotent; audited. -v dry_run=1 rolls back.
\set ON_ERROR_STOP 1
begin;
create temp table given(id uuid, name text, label text) on commit drop;
insert into given values
 ('d96be7af-0f91-4a6a-9616-ebf2e7ab584f','خليل الوجيه','أ.د.'),
 ('9bb82930-a9cb-4291-9b9a-29d95e0df924','عبدالوهاب الكحلاني','د.'),
 ('fe1e20e9-d798-4066-96b7-1a5403e5bd12','تركي القباني','د.'),
 ('7aea7a37-d5f7-471e-81f5-ecf12cf6dcf8','عبدالفتاح القرص','د.'),
 ('f8419345-0e45-4c52-8da4-2c6e90037f58','عمار الذيباني','د.'),
 ('c58e06d7-8caf-4f55-8ca2-8f1cef4bffed','ناصر الاخرم','د.'),
 ('d60f24f1-01d0-4589-ae92-bfe0bb88f418','احمد عبية','أ.د.'),
 ('df4ef06f-7150-438e-86f5-fc11c22a3e42','أيوب القدمي','د.'),
 ('24056207-a99f-4add-a33c-7337aa33a726','أحمد جمال الدين','د.'),
 ('1f54fd57-9127-43d2-9955-0092dba298b4','محمد صادق الأعور','أ.م.د.'),
 ('7e0778cd-1c55-4d61-ad9b-67668268e0a5','صبار الحجوري','د.');
create temp table todo on commit drop as
select u.id, u.organization_id, t.id title_id from given g
join qarar_iam.users u on u.id = g.id and u.full_name_ar = g.name and u.academic_title_id is null
join qarar_iam.academic_titles t on t.organization_id = u.organization_id and t.label_ar = g.label and t.is_active;
update qarar_iam.users u set academic_title_id = d.title_id, updated_at = clock_timestamp() from todo d where u.id = d.id;
select count(qarar_audit.append_audit_log(organization_id, 'iam.user.academic_title', 'users', id,
  jsonb_build_object('academic_title_id', title_id, 'source', 'repair 20261228: university council minutes no. 3'))::text) as audited from todo;
select qarar_iam.titled_name(id) from todo order by 1;
\if :{?dry_run}
rollback;
\else
commit;
\endif
