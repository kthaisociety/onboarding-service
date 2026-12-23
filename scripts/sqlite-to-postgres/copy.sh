#!/usr/bin/env bash
# Copies onboarding-service's SQLite data into Postgres and checks that every value matches (IT-147).
# Run on the Dokploy host, as root, with schema.sql next to it:
#
#   copy.sh --volume <docker volume> --container <postgres container> --db <name> --user <name> --label <text>
#
#   --live      allow the volume to be in use: only for a rehearsal, since writes during the copy are missed
#   --replace   allow Postgres to have rows already, and delete them. NEVER after the app runs on Postgres.
#
# The SQLite volume is only read. Postgres is changed in one transaction: all or nothing. A consistent copy
# of the SQLite file stays in $IT147_DIR/<label>-<time>/onboarding.db (default /root/it-147): personal data.
set -euo pipefail
umask 077

VOLUME='' CONTAINER='' DB='' DBUSER='' LABEL='' LIVE='' REPLACE=''
while [ $# -gt 0 ]; do
  case "$1" in
    --volume) VOLUME=$2; shift 2 ;;
    --container) CONTAINER=$2; shift 2 ;;
    --db) DB=$2; shift 2 ;;
    --user) DBUSER=$2; shift 2 ;;
    --label) LABEL=$2; shift 2 ;;
    --live) LIVE=1; shift ;;
    --replace) REPLACE=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
stop() { echo "STOP: $*" >&2; exit 1; }
for v in VOLUME CONTAINER DB DBUSER LABEL; do [ -n "${!v}" ] || stop "missing argument for $v, see the top of this file"; done
SCHEMA="$(cd "$(dirname "$0")" && pwd)/schema.sql"
[ -s "$SCHEMA" ] || stop "schema.sql must be next to this script"

# Every column of every table, with its type: i = whole number, t = text, z = time.
TABLES='onboarding_records onboarding_tokens onboarding_email_settings'
columns() {
  case "$1" in
    onboarding_records) echo id:i created_at:z updated_at:z deleted_at:z application_id:t first_name:t last_name:t \
      personal_email:t assigned_team:t state:t kth_email:t kthais_email:t failure_reason:t ;;
    onboarding_tokens) echo id:i created_at:z updated_at:z deleted_at:z onboarding_record_id:i purpose:t \
      token_hash:t expires_at:z used_at:z ;;
    onboarding_email_settings) echo id:i created_at:z updated_at:z deleted_at:z start_intro_text:t \
      confirm_intro_text:t account_intro_text:t mattermost_intro_text:t contract_intro_text:t contract_url:t \
      bylaws_url:t luma_kickoff_url:t updated_by_email:t ;;
  esac
}
names() { local c out=''; for c in $(columns "$1"); do out="$out,${c%:*}"; done; echo "${out#,}"; }

# The same rows as text from either database, to compare: text as hex (so quotes, line breaks and NULL can't be
# confused) and times as whole seconds (Postgres keeps microseconds, the SQLite file has nanoseconds).
compare_query() { # sqlite|postgres table
  local c n out=''
  for c in $(columns "$2"); do
    n=${c%:*}
    case "$1:${c#*:}" in
      *:i) out="$out,coalesce(cast($n as text),'NULL')" ;;
      sqlite:t) out="$out,case when $n is null then 'NULL' else 'x'||hex(cast($n as blob)) end" ;;
      postgres:t) out="$out,coalesce('x'||upper(encode(convert_to($n,'UTF8'),'hex')),'NULL')" ;;
      sqlite:z) out="$out,case when $n is null then 'NULL' else coalesce(strftime('%s',$n),'UNREADABLE') end" ;;
      postgres:z) out="$out,coalesce(cast(cast(floor(extract(epoch from $n)) as bigint) as text),'NULL')" ;;
    esac
  done
  echo "select ${out#,} from $2 order by id;"
}
# Rows in Postgres's COPY text format: one line per row, with backslashes, tabs and line breaks escaped, so no
# value can be read as NULL (\N), the end of the data (\.) or a new row.
export_query() { # table
  local c escape out=''
  # Quoted heredoc: bash leaves the backslashes alone.
  escape=$(cat <<'SQL'
coalesce(replace(replace(replace(replace(cast(COL as text),'\','\\'),char(9),'\t'),char(10),'\n'),char(13),'\r'),'\N')
SQL
)
  for c in $(columns "$1"); do out="$out,${escape//COL/${c%:*}}"; done
  printf '%s\n' "select ${out#,} from $1 order by id;"
}
# Terse errors: the default ones print the failing row, which is personal data.
pg() { docker exec -i "$CONTAINER" psql -X -q -At -F'|' -v ON_ERROR_STOP=1 -v VERBOSITY=terse -U "$DBUSER" -d "$DB" "$@"; }

# --- Before changing anything ---
docker volume inspect "$VOLUME" >/dev/null 2>&1 || stop "no volume $VOLUME"   # docker run would create it, empty
check_unused() {
  local running
  [ -z "$LIVE" ] || return 0
  running=$(docker ps -q --filter "volume=$VOLUME") || stop "can't list the running containers"
  [ -z "$running" ] || stop "a running container uses $VOLUME: stop the app first"
}
check_unused
[ "$(pg -c 'select current_database()')" = "$DB" ] || stop "can't reach Postgres"
existing=0
for t in $TABLES; do
  if [ "$(pg -c "select to_regclass('public.$t') is not null")" = t ]; then
    existing=$((existing + $(pg -c "select count(*) from public.$t")))
  fi
done
[ "$existing" = 0 ] || [ -n "$REPLACE" ] || stop "Postgres already has $existing rows"

# --- Back up and export the SQLite file ---
OUT="${IT147_DIR:-/root/it-147}/$LABEL-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$(dirname "$OUT")"; mkdir "$OUT"
trap 'rm -f "$OUT"/*.copy "$OUT"/*.txt "$OUT"/*.sql "$OUT"/export.sh' EXIT   # the backup, onboarding.db, stays
{
  echo 'set -eu; umask 077; apk add -q sqlite'
  echo '[ -s /from/onboarding.db ] || { echo "STOP: no onboarding.db in the volume"; exit 1; }'
  echo 'sqlite3 -readonly /from/onboarding.db ".backup /out/onboarding.db"'
  echo 'q() { sqlite3 -readonly -bail /out/onboarding.db "$@"; }'
  echo '[ "$(q "pragma integrity_check")" = ok ] || { echo "STOP: the SQLite file is damaged"; exit 1; }'
  # A table or column this script doesn't know would be lost without a word.
  echo "known='$(for t in $TABLES; do echo "$t"; done | sort | tr '\n' ' ')'"
  echo 'found=$(q "select name from sqlite_master where type='"'table'"' and name not like '"'sqlite_%'"' order by name" | tr "\n" " ")'
  echo '[ "$known" = "$found" ] || { echo "STOP: unexpected tables: $found"; exit 1; }'
  for t in $TABLES; do
    echo "known='$(names "$t" | tr ',' '\n' | sort | tr '\n' ' ')'"
    echo "found=\$(q \"select name from pragma_table_info('$t')\" | sort | tr '\\n' ' ')"
    echo "[ \"\$known\" = \"\$found\" ] || { echo \"STOP: $t has other columns: \$found\"; exit 1; }"
    export_query "$t" > "$OUT/$t.export.sql"
    compare_query sqlite "$t" > "$OUT/$t.compare.sql"
    echo "q -cmd '.mode tabs' < /out/$t.export.sql > /out/$t.copy"
    echo "q -cmd '.separator |' < /out/$t.compare.sql > /out/$t.sqlite.txt"
  done
} > "$OUT/export.sh"
docker run --rm -v "$VOLUME":/from:ro -v "$OUT":/out alpine:3.22 sh /out/export.sh
echo "backup: $OUT/onboarding.db"
check_unused   # again: the app may have started during the backup, and written something it missed

# --- Copy, in one transaction ---
{
  echo 'begin;'
  if [ "$(pg -c "select to_regclass('public.onboarding_records') is not null")" = f ]; then cat "$SCHEMA"; fi
  # Nothing else can write to the tables until the commit.
  for t in $TABLES; do echo "lock table public.$t in access exclusive mode;"; done
  for t in $TABLES; do
    if [ -n "$REPLACE" ]; then
      echo "delete from public.$t;"
    else
      # Checked again under the lock: rows may have been written since the first check.
      echo "do \$\$ begin if exists (select from public.$t) then raise exception 'STOP: $t already has rows, nothing was changed'; end if; end \$\$;"
    fi
    echo "copy public.$t ($(names "$t")) from stdin;"
    cat "$OUT/$t.copy"
    echo '\.'
    # The rows brought their own ids: new ones must continue after the highest.
    echo "select from setval(pg_get_serial_sequence('public.$t','id'), (select coalesce(max(id),1) from public.$t), (select count(*) > 0 from public.$t));"
  done
  echo 'commit;'
} | pg -f - >/dev/null
echo 'copied'

# --- Compare every value ---
failed=0
for t in $TABLES; do
  pg -c "$(compare_query postgres "$t")" > "$OUT/$t.postgres.txt"
  a=$(wc -l < "$OUT/$t.sqlite.txt" | tr -d ' '); b=$(wc -l < "$OUT/$t.postgres.txt" | tr -d ' ')
  if cmp -s "$OUT/$t.sqlite.txt" "$OUT/$t.postgres.txt" && ! grep -q UNREADABLE "$OUT/$t.sqlite.txt"; then
    echo "identical: $t, $b rows"
  else
    failed=1
    ids=$({ diff "$OUT/$t.sqlite.txt" "$OUT/$t.postgres.txt" || true; } | sed -n 's/^[<>] \([0-9]*\)|.*/\1/p' | sort -un | head -20 | tr '\n' ' ')
    echo "DIFFERENT: $t, SQLite $a rows, Postgres $b rows, ids: $ids" >&2
  fi
done
[ "$failed" = 0 ] || stop "the data doesn't match: don't release"
echo 'OK: every value matches'
