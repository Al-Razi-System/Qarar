-- Owner's request (12 December 2026): delete the trial University Council meeting MTG-2026-000001 and everything
-- that exists only because of it: its two topics, two decisions, two tasks and every row that depends on them.
-- Scoped by reference to these records only; shared rows (users, councils, topic types) are never touched.
-- Applied on dev on 13 December 2026 after a full backup; its oversight alerts were removed in the same session.
-- Idempotent: once the meeting is gone the script finds nothing and deletes nothing.
-- Run with psql -v dry_run=1 to list what would be deleted and roll back; without it the deletion commits.
\set ON_ERROR_STOP 1
begin;
create temp table repair_targets(tbl regclass, id uuid, primary key(tbl,id)) on commit drop;
insert into repair_targets select 'qarar_meetings.meetings', id from qarar_meetings.meetings where meeting_no='MTG-2026-000001'
  and organization_id='00000000-0000-0000-0000-000000000001';
-- Only topics that no other meeting lists.
insert into repair_targets select distinct 'qarar_topics.topics'::regclass, ai.topic_id from qarar_meetings.agenda_items ai
  where ai.meeting_id in (select id from repair_targets)
    and not exists (select 1 from qarar_meetings.agenda_items o where o.topic_id=ai.topic_id and o.meeting_id not in (select id from repair_targets));
-- Breadth-first over every foreign key that points at a collected row.
do $$ declare r record; added bigint; rounds int := 0; begin
  loop
    added := 0; rounds := rounds + 1;
    for r in select c.conrelid::regclass child, a.attname col, c.confrelid::regclass parent
      from pg_constraint c join pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
      where c.contype='f' and c.confrelid in (select distinct tbl from repair_targets)
        and (select attname from pg_attribute where attrelid=c.confrelid and attnum=c.confkey[1])='id'
        and exists (select 1 from pg_attribute where attrelid=c.conrelid and attname='id' and not attisdropped)
    loop
      execute format('insert into repair_targets select %L::regclass, x.id from %s x where x.%I in (select id from repair_targets where tbl=%L::regclass) on conflict do nothing', r.child, r.child, r.col, r.parent);
      get diagnostics added = row_count;
      if added > 0 then rounds := 0; end if;
    end loop;
    exit when rounds >= 2;
  end loop;
end $$;
-- Rows of tables without an id column that point at a collected row (leaves: nothing can reference them by id).
create temp table repair_leaves(child regclass, col name, parent regclass) on commit drop;
insert into repair_leaves select c.conrelid::regclass, a.attname, c.confrelid::regclass
  from pg_constraint c join pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
  where c.contype='f' and c.confrelid in (select distinct tbl from repair_targets)
    and not exists (select 1 from pg_attribute where attrelid=c.conrelid and attname='id' and not attisdropped);
create temp table repair_leaf_counts(tbl text, n bigint) on commit drop;
do $$ declare r record; n bigint; begin
  for r in select * from repair_leaves loop
    execute format('select count(*) from %s where %I in (select id from repair_targets where tbl=%L::regclass)', r.child, r.col, r.parent) into n;
    if n > 0 then insert into repair_leaf_counts values (r.child::text||' ('||r.col||')', n); end if;
  end loop;
end $$;
select tbl as "الجدول", n as "عدد الصفوف" from (select tbl::text, count(*) n from repair_targets group by tbl union all select tbl, n from repair_leaf_counts) x order by 1;
-- Notifications about these records (no foreign key; matched on their ids).
create temp table repair_notifications as
  select o.id from qarar_governance.notification_outbox o
  where o.aggregate_id in (select id from repair_targets) or exists (select 1 from repair_targets t where o.payload::text like '%'||t.id||'%');
select count(*) as "إشعارات واتساب" from repair_notifications;
select count(*) as "إشعارات الجرس" from qarar_governance.user_notifications n where n.source_id in (select id from repair_targets);
\if :{?dry_run}
rollback;
\else
set local session_replication_role = replica;
do $$ declare r record; begin
  for r in select * from repair_leaves loop
    execute format('delete from %s where %I in (select id from repair_targets where tbl=%L::regclass)', r.child, r.col, r.parent);
  end loop;
end $$;
do $$ declare r record; begin
  for r in select distinct tbl from repair_targets loop
    execute format('delete from %s where id in (select id from repair_targets where tbl=%L::regclass)', r.tbl, r.tbl);
  end loop;
end $$;
delete from qarar_governance.user_notifications n where n.source_id in (select id from repair_targets);
-- Delivery attempts hang off deliveries, which hang off the outbox: remove them first. The first run
-- (12 December) missed this level and left 15 orphaned attempts, removed on 13 December.
delete from qarar_governance.notification_delivery_attempts a
  using qarar_governance.notification_deliveries d
  where a.delivery_id = d.id and a.organization_id = d.organization_id
    and d.outbox_event_id in (select id from repair_notifications);
do $$ declare r record; begin
  for r in select c.conrelid::regclass child, a.attname col from pg_constraint c join pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1]
    where c.contype='f' and c.confrelid='qarar_governance.notification_outbox'::regclass loop
    execute format('delete from %s where %I in (select id from repair_notifications)', r.child, r.col);
  end loop;
end $$;
delete from qarar_governance.notification_outbox where id in (select id from repair_notifications);
-- Oversight alerts point at their subject by id without a foreign key; drop those about the deleted records.
delete from qarar_governance.user_notifications n where exists (select 1 from repair_targets t where n.link_path like '%'||t.id||'%');
delete from qarar_governance.oversight_violations v where v.subject_id in (select id from repair_targets);
set local session_replication_role = origin;
-- Prove nothing dangles: every Qarar foreign key, single- or multi-column, still resolves.
-- Deletes above ran with triggers off, so the database itself did not check this.
do $$ declare r record; n bigint; cond text; nonnull text; begin
  for r in select c.conname, c.conrelid, c.confrelid, c.conkey, c.confkey from pg_constraint c
    join pg_namespace ns on ns.oid=c.connamespace where c.contype='f' and ns.nspname like 'qarar%' loop
    select string_agg(format('x.%I = p.%I', a.attname, b.attname), ' and '),
           string_agg(format('x.%I is not null', a.attname), ' and ')
      into cond, nonnull
      from unnest(r.conkey, r.confkey) k(ck, pk)
      join pg_attribute a on a.attrelid=r.conrelid and a.attnum=k.ck
      join pg_attribute b on b.attrelid=r.confrelid and b.attnum=k.pk;
    execute format('select count(*) from %s x where %s and not exists (select 1 from %s p where %s)',
      r.conrelid::regclass, nonnull, r.confrelid::regclass, cond) into n;
    if n > 0 then raise exception 'dangling reference % on % (% rows)', r.conname, r.conrelid::regclass, n; end if;
  end loop;
end $$;
commit;
\endif
