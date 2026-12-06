-- Topic domains (the general classification, TCL) become a managed, ordered list so the agenda and the minutes
-- can follow the university's order: opening, administrative and financial, academic, quality, graduate studies,
-- students, and whatever comes up. Opening and "what comes up" are system domains: they stay first and last.
-- Impact map: docs/engineering/impact/TOPIC_DOMAINS_20261206_AR.md
begin;

alter table qarar_governance.topic_classifications_v2
  add column sort_order integer,
  add column is_system boolean not null default false,
  add column system_key text;
update qarar_governance.topic_classifications_v2 c set sort_order = n.rn + 1000
  from (select id, row_number() over (partition by organization_id order by created_at, id) rn from qarar_governance.topic_classifications_v2) n
 where n.id = c.id;
alter table qarar_governance.topic_classifications_v2
  alter column sort_order set not null,
  add constraint topic_classifications_system_key_chk check (system_key is null or system_key ~ '^[a-z][a-z0-9_]*$'),
  add constraint topic_classifications_system_flag_chk check (not is_system or system_key is not null);
create unique index topic_classifications_system_key_uq on qarar_governance.topic_classifications_v2(organization_id, system_key) where system_key is not null;

-- Seed one organization with the seven university domains. Idempotent: rows are found by their system key,
-- and the existing "academic" domain is reused so the types that already use it keep their domain.
create function qarar_governance.seed_topic_domains_v2(p_organization_id uuid, p_actor_user_id uuid)
returns void language plpgsql volatile security definer set search_path=pg_catalog as $$
declare d record; v_ref text; v_id uuid; v_value bigint;
begin
  for d in select * from (values
    (1,'opening','الافتتاح',true),(2,'administrative_financial','الشؤون الإدارية والمالية',false),
    (3,'academic','الشؤون الأكاديمية والتعليمية',false),(4,'quality_development','الجودة والتطوير',false),
    (5,'graduate_research','دراسات عليا وبحث علمي',false),(6,'student_affairs','شؤون طلاب',false),
    (7,'emerging','ما يستجد من أعمال',true)) as t(position,key,name_ar,is_system) order by 1
  loop
    select id into v_id from qarar_governance.topic_classifications_v2
     where organization_id=p_organization_id and (system_key=d.key or (system_key is null and code=d.key)) limit 1;
    if v_id is null then
      -- The shared generator reads the organization from the signed-in user; seeding names it explicitly, from the same counter.
      insert into qarar_governance.reference_counters_v2(organization_id,entity_prefix,reference_year,last_value)
      values(p_organization_id,'TCL',extract(year from clock_timestamp())::integer,1)
      on conflict(organization_id,entity_prefix,reference_year) do update set last_value=qarar_governance.reference_counters_v2.last_value+1,updated_at=clock_timestamp()
      returning last_value into v_value;
      v_ref:=format('TCL-%s-%s',extract(year from clock_timestamp())::integer,lpad(v_value::text,6,'0'));
      insert into qarar_governance.topic_classifications_v2(organization_id,reference_number,code,name_ar,status,activation_allowed,effective_from,created_by_user_id,sort_order,is_system,system_key)
      values(p_organization_id,v_ref,d.key,d.name_ar,'effective',true,current_date,p_actor_user_id,d.position,d.is_system,d.key);
    else
      update qarar_governance.topic_classifications_v2
         set name_ar=d.name_ar,sort_order=d.position,is_system=d.is_system,system_key=d.key,
             status=case when status='retired' then 'effective' else status end,
             activation_allowed=true,updated_at=clock_timestamp()
       where id=v_id;
    end if;
  end loop;
end $$;

create function qarar_governance.list_topic_domains_v2()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare o uuid:=qarar_iam.current_organization_id();
begin
  perform qarar_iam.assert_permission('governance.model.read',null);
  return jsonb_build_object('items',coalesce((
    select jsonb_agg(jsonb_build_object('id',c.id,'reference_number',c.reference_number,'code',c.code,'name_ar',c.name_ar,
      'sort_order',c.sort_order,'is_system',c.is_system,'system_key',c.system_key,'is_active',c.status<>'retired',
      'type_count',(select count(distinct v.topic_type_id) from qarar_governance.topic_type_versions_v2 v where v.classification_id=c.id and v.organization_id=c.organization_id))
      order by c.sort_order,c.name_ar) from qarar_governance.topic_classifications_v2 c where c.organization_id=o),'[]'::jsonb));
end $$;

create function qarar_governance.save_topic_domain_v2(p_domain_id uuid, p_name_ar text)
returns jsonb language plpgsql volatile security definer set search_path=pg_catalog as $$
declare o uuid:=qarar_iam.current_organization_id(); actor uuid:=auth.uid(); v_name text:=btrim(coalesce(p_name_ar,''));
  r qarar_governance.topic_classifications_v2%rowtype; v_ref text; v_emerging integer;
begin
  perform qarar_iam.assert_permission('governance.model.edit',null);
  if o is null or actor is null then raise exception using errcode='42501',message='يلزم تسجيل الدخول.'; end if;
  if char_length(v_name) not between 2 and 200 then raise exception using errcode='22023',message='اكتب اسم المجال من حرفين إلى 200 حرف.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(o::text||':topic-domains',0));
  if exists(select 1 from qarar_governance.topic_classifications_v2 where organization_id=o and lower(btrim(name_ar))=lower(v_name) and id is distinct from p_domain_id) then
    raise exception using errcode='23505',message='يوجد مجال بالاسم نفسه.';
  end if;
  if p_domain_id is null then
    v_ref:=qarar_governance.next_v2_reference('TCL');
    select sort_order into v_emerging from qarar_governance.topic_classifications_v2 where organization_id=o and system_key='emerging';
    if v_emerging is null then select coalesce(max(sort_order),0)+1 into v_emerging from qarar_governance.topic_classifications_v2 where organization_id=o;
    else update qarar_governance.topic_classifications_v2 set sort_order=sort_order+1,updated_at=clock_timestamp() where organization_id=o and sort_order>=v_emerging; end if;
    insert into qarar_governance.topic_classifications_v2(organization_id,reference_number,code,name_ar,status,activation_allowed,effective_from,created_by_user_id,sort_order)
    values(o,v_ref,lower(replace(v_ref,'-','_')),v_name,'effective',true,current_date,actor,v_emerging) returning * into r;
    perform qarar_audit.append_audit_log(o,'governance.topic_domain.create','topic_classifications_v2',r.id,jsonb_build_object('name_ar',r.name_ar));
  else
    select * into r from qarar_governance.topic_classifications_v2 where id=p_domain_id and organization_id=o for update;
    if not found then raise exception using errcode='P0002',message='تعذر العثور على المجال.'; end if;
    if r.is_system then raise exception using errcode='55000',message='المجال النظامي ثابت ولا يُعدَّل اسمه.'; end if;
    update qarar_governance.topic_classifications_v2 set name_ar=v_name,updated_at=clock_timestamp() where id=r.id returning * into r;
    perform qarar_audit.append_audit_log(o,'governance.topic_domain.rename','topic_classifications_v2',r.id,jsonb_build_object('name_ar',r.name_ar));
  end if;
  return jsonb_build_object('id',r.id,'reference_number',r.reference_number,'code',r.code,'name_ar',r.name_ar,'sort_order',r.sort_order,
    'is_system',r.is_system,'system_key',r.system_key,'is_active',r.status<>'retired');
end $$;

create function qarar_governance.reorder_topic_domains_v2(p_ordered_ids uuid[])
returns jsonb language plpgsql volatile security definer set search_path=pg_catalog as $$
declare o uuid:=qarar_iam.current_organization_id(); v_movable integer; v_given integer; v_matched integer; v_position integer:=1;
begin
  perform qarar_iam.assert_permission('governance.model.edit',null);
  if o is null or auth.uid() is null then raise exception using errcode='42501',message='يلزم تسجيل الدخول.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(o::text||':topic-domains',0));
  select count(*) into v_movable from qarar_governance.topic_classifications_v2 where organization_id=o and not is_system;
  v_given:=coalesce(cardinality(p_ordered_ids),0);
  select count(*) into v_matched from qarar_governance.topic_classifications_v2 where organization_id=o and not is_system and id=any(p_ordered_ids);
  if v_given<>v_movable or v_matched<>v_movable or (select count(distinct x) from unnest(p_ordered_ids) x)<>v_given then
    raise exception using errcode='22023',message='أرسل ترتيب كل المجالات القابلة للترتيب دون نقص أو تكرار.';
  end if;
  update qarar_governance.topic_classifications_v2 set sort_order=1,updated_at=clock_timestamp() where organization_id=o and system_key='opening';
  if exists(select 1 from qarar_governance.topic_classifications_v2 where organization_id=o and system_key='opening') then v_position:=2; end if;
  update qarar_governance.topic_classifications_v2 c set sort_order=v_position-1+u.ord,updated_at=clock_timestamp()
    from unnest(p_ordered_ids) with ordinality u(id,ord) where c.id=u.id and c.organization_id=o;
  update qarar_governance.topic_classifications_v2 set sort_order=v_position+v_movable,updated_at=clock_timestamp() where organization_id=o and system_key='emerging';
  perform qarar_audit.append_audit_log(o,'governance.topic_domain.reorder','topic_classifications_v2',null,jsonb_build_object('ordered_ids',to_jsonb(p_ordered_ids)));
  return qarar_governance.list_topic_domains_v2();
end $$;

create function qarar_governance.set_topic_domain_active_v2(p_domain_id uuid, p_active boolean)
returns jsonb language plpgsql volatile security definer set search_path=pg_catalog as $$
declare o uuid:=qarar_iam.current_organization_id(); r qarar_governance.topic_classifications_v2%rowtype;
begin
  perform qarar_iam.assert_permission('governance.model.edit',null);
  if o is null or auth.uid() is null or p_active is null then raise exception using errcode='22023',message='حدد المجال والإجراء.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(o::text||':topic-domains',0));
  select * into r from qarar_governance.topic_classifications_v2 where id=p_domain_id and organization_id=o for update;
  if not found then raise exception using errcode='P0002',message='تعذر العثور على المجال.'; end if;
  if r.is_system then raise exception using errcode='55000',message='المجال النظامي لا يُوقَف.'; end if;
  if not p_active and exists(select 1 from qarar_governance.topic_type_versions_v2 where classification_id=r.id and organization_id=o) then
    raise exception using errcode='55000',message='انقل تصنيفات هذا المجال إلى مجال آخر قبل إيقافه.';
  end if;
  update qarar_governance.topic_classifications_v2 set status=case when p_active then 'effective' else 'retired' end,activation_allowed=true,updated_at=clock_timestamp() where id=r.id;
  perform qarar_audit.append_audit_log(o,case when p_active then 'governance.topic_domain.resume' else 'governance.topic_domain.stop' end,'topic_classifications_v2',r.id,jsonb_build_object('name_ar',r.name_ar));
  return qarar_governance.list_topic_domains_v2();
end $$;

create function qarar_governance.delete_topic_domain_v2(p_domain_id uuid)
returns jsonb language plpgsql volatile security definer set search_path=pg_catalog as $$
declare o uuid:=qarar_iam.current_organization_id(); r qarar_governance.topic_classifications_v2%rowtype;
begin
  perform qarar_iam.assert_permission('governance.model.edit',null);
  if o is null or auth.uid() is null then raise exception using errcode='42501',message='يلزم تسجيل الدخول.'; end if;
  perform pg_advisory_xact_lock(hashtextextended(o::text||':topic-domains',0));
  select * into r from qarar_governance.topic_classifications_v2 where id=p_domain_id and organization_id=o for update;
  if not found then raise exception using errcode='P0002',message='تعذر العثور على المجال.'; end if;
  if r.is_system then raise exception using errcode='55000',message='المجال النظامي لا يُحذف.'; end if;
  if exists(select 1 from qarar_governance.topic_type_versions_v2 where classification_id=r.id and organization_id=o) then
    raise exception using errcode='55000',message='لا يُحذف مجال عليه تصنيفات؛ انقلها إلى مجال آخر أولاً.';
  end if;
  delete from qarar_governance.topic_classifications_v2 where id=r.id;
  perform qarar_audit.append_audit_log(o,'governance.topic_domain.delete','topic_classifications_v2',r.id,jsonb_build_object('name_ar',r.name_ar));
  return qarar_governance.list_topic_domains_v2();
end $$;

create function api_v2.list_topic_domains_v2() returns jsonb language sql stable security definer set search_path=pg_catalog
as $$select qarar_governance.list_topic_domains_v2()$$;
create function api_v2.save_topic_domain_v2(p_domain_id uuid, p_name_ar text) returns jsonb language sql volatile security definer set search_path=pg_catalog
as $$select qarar_governance.save_topic_domain_v2($1,$2)$$;
create function api_v2.reorder_topic_domains_v2(p_ordered_ids uuid[]) returns jsonb language sql volatile security definer set search_path=pg_catalog
as $$select qarar_governance.reorder_topic_domains_v2($1)$$;
create function api_v2.set_topic_domain_active_v2(p_domain_id uuid, p_active boolean) returns jsonb language sql volatile security definer set search_path=pg_catalog
as $$select qarar_governance.set_topic_domain_active_v2($1,$2)$$;
create function api_v2.delete_topic_domain_v2(p_domain_id uuid) returns jsonb language sql volatile security definer set search_path=pg_catalog
as $$select qarar_governance.delete_topic_domain_v2($1)$$;

alter function qarar_governance.seed_topic_domains_v2(uuid,uuid) owner to qarar_governance_executor;
alter function qarar_governance.list_topic_domains_v2() owner to qarar_governance_executor;
alter function qarar_governance.save_topic_domain_v2(uuid,text) owner to qarar_governance_executor;
alter function qarar_governance.reorder_topic_domains_v2(uuid[]) owner to qarar_governance_executor;
alter function qarar_governance.set_topic_domain_active_v2(uuid,boolean) owner to qarar_governance_executor;
alter function qarar_governance.delete_topic_domain_v2(uuid) owner to qarar_governance_executor;
alter function api_v2.list_topic_domains_v2() owner to qarar_api_executor;
alter function api_v2.save_topic_domain_v2(uuid,text) owner to qarar_api_executor;
alter function api_v2.reorder_topic_domains_v2(uuid[]) owner to qarar_api_executor;
alter function api_v2.set_topic_domain_active_v2(uuid,boolean) owner to qarar_api_executor;
alter function api_v2.delete_topic_domain_v2(uuid) owner to qarar_api_executor;

revoke all on function qarar_governance.seed_topic_domains_v2(uuid,uuid),qarar_governance.list_topic_domains_v2(),
  qarar_governance.save_topic_domain_v2(uuid,text),qarar_governance.reorder_topic_domains_v2(uuid[]),
  qarar_governance.set_topic_domain_active_v2(uuid,boolean),qarar_governance.delete_topic_domain_v2(uuid) from public,anon,authenticated,service_role;
revoke all on function api_v2.list_topic_domains_v2(),api_v2.save_topic_domain_v2(uuid,text),api_v2.reorder_topic_domains_v2(uuid[]),
  api_v2.set_topic_domain_active_v2(uuid,boolean),api_v2.delete_topic_domain_v2(uuid) from public,anon,service_role;
grant execute on function qarar_governance.list_topic_domains_v2(),qarar_governance.save_topic_domain_v2(uuid,text),
  qarar_governance.reorder_topic_domains_v2(uuid[]),qarar_governance.set_topic_domain_active_v2(uuid,boolean),
  qarar_governance.delete_topic_domain_v2(uuid) to qarar_api_executor;
grant execute on function api_v2.list_topic_domains_v2(),api_v2.save_topic_domain_v2(uuid,text),api_v2.reorder_topic_domains_v2(uuid[]),
  api_v2.set_topic_domain_active_v2(uuid,boolean),api_v2.delete_topic_domain_v2(uuid) to authenticated;

insert into qarar_architecture.function_registry(function_oid,function_name,identity_arguments,module_code,owning_schema,is_rls_predicate)
select p.oid,p.proname,pg_get_function_identity_arguments(p.oid),'governance','qarar_governance',false
from pg_proc p where p.pronamespace='qarar_governance'::regnamespace
  and p.proname in ('seed_topic_domains_v2','list_topic_domains_v2','save_topic_domain_v2','reorder_topic_domains_v2','set_topic_domain_active_v2','delete_topic_domain_v2')
on conflict(function_oid) do update set function_name=excluded.function_name,identity_arguments=excluded.identity_arguments,
  module_code=excluded.module_code,owning_schema=excluded.owning_schema,is_rls_predicate=false;

insert into qarar_architecture.api_contract_registry(api_version,contract_name,implementation_schema,implementation_name,identity_arguments,module_code,audience)
values
('v2','list_topic_domains_v2','qarar_governance','list_topic_domains_v2','','governance','authenticated'),
('v2','save_topic_domain_v2','qarar_governance','save_topic_domain_v2','p_domain_id uuid, p_name_ar text','governance','authenticated'),
('v2','reorder_topic_domains_v2','qarar_governance','reorder_topic_domains_v2','p_ordered_ids uuid[]','governance','authenticated'),
('v2','set_topic_domain_active_v2','qarar_governance','set_topic_domain_active_v2','p_domain_id uuid, p_active boolean','governance','authenticated'),
('v2','delete_topic_domain_v2','qarar_governance','delete_topic_domain_v2','p_domain_id uuid','governance','authenticated')
on conflict(api_version,contract_name,identity_arguments) do update set implementation_schema=excluded.implementation_schema,
  implementation_name=excluded.implementation_name,module_code=excluded.module_code,audience=excluded.audience;

-- The university's own organization gets the seven domains now; other organizations seed on demand.
select qarar_governance.seed_topic_domains_v2(o.id,u.id)
from qarar_core.organizations o
join lateral (select id from qarar_iam.users where organization_id=o.id and is_system_admin order by created_at limit 1) u on true
where o.id='00000000-0000-0000-0000-000000000001';

notify pgrst,'reload schema';
commit;
