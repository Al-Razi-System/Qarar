-- Found in the devqarar run of 16 December 2026: for a topic whose route has not started, get_topic_workflow returned
-- its steps as the text '[]' instead of an empty list, and the topic page failed to open. Production holds three such
-- topics (live topics of 12 December). The empty list is now a JSON array.
-- Impact map: docs/engineering/impact/TOPIC_REJECTION_RETURN_TO_ORIGIN_20261214_AR.md (section «تجربة 16 ديسمبر»).
begin;

CREATE OR REPLACE FUNCTION qarar_governance.get_topic_workflow(p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'qarar_governance'
AS $function$
declare o uuid:=qarar_iam.current_organization_id();u uuid;result jsonb;
begin
 select current_unit_id into u from qarar_topics.topics where id=p_topic_id and organization_id=o;
 if u is null then raise exception using errcode='P0002',message='الموضوع غير موجود';end if;
 if not qarar_topics.can_read_topic(p_topic_id) then raise exception 'permission denied: topics.read' using errcode='42501'; end if;
 select jsonb_build_object('instance_id',i.id,'status',i.status,'current_step_id',i.current_step_id,
  'steps',coalesce(jsonb_agg(to_jsonb(s) order by s.sequence_no),'[]')) into result
 from qarar_governance.workflow_instances i left join qarar_governance.workflow_instance_steps s on s.workflow_instance_id=i.id
 where i.topic_id=p_topic_id and i.organization_id=o group by i.id;
 return coalesce(result,jsonb_build_object('topic_id',p_topic_id,'status','not_started','steps','[]'::jsonb));
end $function$

;

notify pgrst,'reload schema';
commit;
