-- One-off, idempotent: move the draft type «رسم السياسة العامة للجامعة» to «الشؤون الإدارية والمالية»
-- and delete the leftover empty domain «مؤسسي». Run as supabase_admin.
begin;
update qarar_governance.topic_type_versions_v2 v
   set classification_id = d.id
  from qarar_governance.topic_classifications_v2 d, qarar_governance.topic_classifications_v2 old
 where v.id = 'b09d5b31-7f3c-4438-8388-c7d9522c09c5' and v.status = 'draft'
   and d.organization_id = v.organization_id and d.system_key = 'administrative_financial'
   and old.id = v.classification_id and old.system_key is null;
delete from qarar_governance.topic_classifications_v2 c
 where c.name_ar = 'مؤسسي' and c.system_key is null
   and not exists (select 1 from qarar_governance.topic_type_versions_v2 v where v.classification_id = c.id);
select name_ar, sort_order, system_key from qarar_governance.topic_classifications_v2 order by sort_order;
commit;
