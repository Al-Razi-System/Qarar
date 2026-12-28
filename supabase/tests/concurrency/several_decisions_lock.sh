#!/usr/bin/env bash
# Two real sessions act on the decisions of one topic at the same time (20261229020000):
#  1. an assignment is being made on a decision while another leader removes that decision;
#  2. the same «إضافة قرار» request is sent twice at once;
#  3. the chair and the rapporteur each add a decision at once.
# It commits the fixture of 202_several_decisions_per_topic_test.sql, so run it against a throwaway database only:
#   PGHOST=… PGPORT=… PGDATABASE=… PGUSER=… supabase/tests/concurrency/several_decisions_lock.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
hold=${QARAR_LOCK_HOLD_SECONDS:-2}
item=c2020000-0000-0000-0000-000000000091
psql_q=(psql -X -q -At -v ON_ERROR_STOP=0)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0
check() { if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "not ok - $1 (have: $2, want: $3)"; failures=$((failures + 1)); fi; }
as() { echo "set local role authenticated; set local request.jwt.claims='{\"sub\":\"c2020000-0000-0000-0000-0000000000$1\",\"role\":\"authenticated\"}';"; }
sql() { "${psql_q[@]}" -c "$1"; }
session() { # session <name> <user> <statement> [seconds to hold the transaction open]
  { echo '\set VERBOSITY verbose'; echo 'begin;'; as "$2"; echo "$3;"; [ -z "${4:-}" ] || echo "select pg_sleep($4);"; echo 'commit;'; } >"$work/$1.sql"
  "${psql_q[@]}" -f "$work/$1.sql" >"$work/$1.out" 2>&1 || true
}
add() { echo "select api_v2.add_agenda_item_decision_v2('$item','$1','$2')->>'id'"; }

[ "$(sql "select exists(select 1 from public.organizations where id='c2020000-0000-0000-0000-000000000001')")" = f ] || { echo "the fixture already exists; use a fresh database" >&2; exit 1; }
{ sed '/^-- Ordering\./,$d' "$here/../database/202_several_decisions_per_topic_test.sql"; echo 'commit;'; } | psql -X -q -v ON_ERROR_STOP=1 >/dev/null

third=$(sql "select id from qarar_decisions.decisions where agenda_item_id='$item' and item_order=3")
token=$(sql "select updated_at from qarar_decisions.decisions where id='$third'")
session assign 11 "select api_v2.propose_decision_assignment_batch_v2('$third','متابعة التقرير الربعي',null,'[{\"kind\":\"user\",\"id\":\"c2020000-0000-0000-0000-000000000013\"}]',null,null,false,gen_random_uuid())->>'decision_id'" "$hold" &
sleep 0.7
session remove 12 "select api_v2.remove_agenda_item_decision_v2('$third','$token')"
wait
check "the assignment is saved on its decision" "$(sql "select count(*) from qarar_meetings.meeting_assignments where decision_id='$third'")" 1
check "removing the decision meanwhile waits, then is refused" "$(grep -c 23514 "$work/remove.out")" 1
check "the decision is still there" "$(sql "select count(*) from qarar_decisions.decisions where id='$third'")" 1

request=c2020000-0000-0000-0000-0000000000f1
session twice1 11 "$(add 'قرار يصل طلبه مرتين.' $request)" "$hold" &
sleep 0.5
session twice2 11 "$(add 'قرار يصل طلبه مرتين.' $request)"
wait
check "a request sent twice at once adds one decision" "$(sql "select count(*) from qarar_decisions.decisions where client_request_id='$request'")" 1
check "and both answers name it" "$(cat "$work/twice1.out" "$work/twice2.out" | grep -E '^[0-9a-f-]{36}$' | sort -u | wc -l)" 1

session chair 11 "$(add 'قرار يضيفه الرئيس.' c2020000-0000-0000-0000-0000000000f2)" "$hold" &
sleep 0.5
session rapporteur 12 "$(add 'قرار يضيفه المقرر.' c2020000-0000-0000-0000-0000000000f3)"
wait
check "two leaders adding at once get two places without a gap" "$(sql "select string_agg(item_order::text,',' order by item_order) from qarar_decisions.decisions where agenda_item_id='$item'")" "1,2,3,4,5,6"
check "and two numbers" "$(sql "select count(distinct decision_no) from qarar_decisions.decisions where agenda_item_id='$item'")" 6

if [ "$failures" -gt 0 ]; then for f in "$work"/*.out; do echo "--- $(basename "$f")"; cat "$f"; done; exit 1; fi
