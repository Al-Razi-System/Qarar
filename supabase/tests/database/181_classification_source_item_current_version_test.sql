-- A stale regulation item chosen for a classification is named in the error envelope.
begin;
create extension if not exists pgtap;
select plan(1);
select is(api_v2.governance_error_envelope('22023','اختر بندًا نشطًا من نص لائحة نافذ',gen_random_uuid())->>'error_code','MODEL_SOURCE_ITEM_NOT_EFFECTIVE','a stale source item is named in the error envelope');
select * from finish();
rollback;
