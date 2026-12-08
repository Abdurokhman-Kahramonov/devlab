#!/usr/bin/env bash
# Lab 2.7 check on db. Commands are single-quoted on purpose (they run later, in check()).
# It only reads: PostgreSQL's catalogs and views, and one login attempt with a wrong password from
# db's own address (it runs `select 1` if it gets in). Check can be clicked again.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

# db's own address on the lab network (from the interface, the real thing).
DB_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
export DB_IP

if ! command -v psql >/dev/null; then
  check "PostgreSQL is installed (sudo apt install postgresql)" 'false'
  finish
fi
sql() { devlab_pg_sql "$@" 2>/dev/null; }
RUNNING=0
devlab_pg_sql 'select 1' >/dev/null 2>&1 && RUNNING=1
export RUNNING
check "PostgreSQL is enabled (starts at boot) and running" \
  'systemctl is-enabled -q postgresql && test "$RUNNING" = 1'
if [ "$RUNNING" != 1 ]; then
  info "devlab can't reach PostgreSQL on db (pg_lsclusters, systemctl status postgresql@16-main, journalctl -u postgresql@16-main)"
  finish
fi

# --- listening on the network -------------------------------------------------------------------
if [ -n "$DB_IP" ]; then
  check "PostgreSQL listens on db's network address ($DB_IP), port 5432" \
    'timeout 3 bash -c "exec 3<>/dev/tcp/$DB_IP/5432"'
else
  check "PostgreSQL listens on db's network address (devlab could not find db's address)" 'false'
fi
LISTEN_NOW=$(sql "show listen_addresses")
# The last listen_addresses line in the config files is the one that counts. (Changed but not
# restarted, its row says "setting could not be applied" in the error column.)
LISTEN_FILE=$(sql "select setting from pg_file_settings where name = 'listen_addresses' order by seqno desc limit 1")
if [ -n "$LISTEN_FILE" ] && [ "$LISTEN_FILE" != "$LISTEN_NOW" ]; then
  info "the configuration says listen_addresses = '$LISTEN_FILE', but PostgreSQL still uses '$LISTEN_NOW': this setting needs a restart (sudo systemctl restart postgresql), a reload is not enough"
elif [ "$LISTEN_NOW" = localhost ]; then
  info "listen_addresses is 'localhost' (the default): PostgreSQL only listens on db's loopback address"
fi

# --- the role and the database ------------------------------------------------------------------
# "can log in|first 14 characters of the stored password|superuser", e.g. "t|SCRAM-SHA-256$|f".
ROLE=$(sql "select case when rolcanlogin then 't' else 'f' end || '|'
                   || coalesce(left(rolpassword, 14), '') || '|'
                   || case when rolsuper then 't' else 'f' end
            from pg_authid where rolname = 'shop'")
export ROLE
check "the role shop can log in and has a password (stored as SCRAM-SHA-256)" \
  'test "${ROLE%%|*}" = t && [[ "$ROLE" == *"|SCRAM-SHA-256\$|"* ]]'
if [ -z "$ROLE" ]; then
  info "there is no role named shop"
elif [ "${ROLE%%|*}" != t ]; then
  info "the role shop exists but may not log in (it needs LOGIN; CREATE USER gives it, CREATE ROLE doesn't)"
elif [[ "$ROLE" == *"||"* ]]; then
  info "the role shop has no password (ALTER ROLE shop PASSWORD '...', or \\password shop in psql)"
elif [[ "$ROLE" == *"|md5"* ]]; then
  info "the role's password is stored as MD5 (password_encryption = md5?); set it again with password_encryption = scram-sha-256, the default"
fi
if [ "${ROLE##*|}" = t ]; then
  info "the role shop is a superuser; the app doesn't need that (and shouldn't have it)"
fi
DB_OWNER=$(sql "select pg_get_userbyid(datdba) from pg_database where datname = 'shop'")
export DB_OWNER
check "the database shop exists and belongs to the role shop" 'test "$DB_OWNER" = shop'
if [ -n "$DB_OWNER" ] && [ "$DB_OWNER" != shop ]; then
  info "the database shop belongs to $DB_OWNER (ALTER DATABASE shop OWNER TO shop)"
fi

# --- pg_hba.conf --------------------------------------------------------------------------------
# pg_hba_file_rules shows the rules as they are in the file now; the running server uses them
# after a reload. The login attempt below tests what the running server really does.
HBA_FILE=$(sql "show hba_file")
HBA_ERRORS=$(sql "select 'line ' || line_number || ': ' || error from pg_hba_file_rules where error is not null")
if [ -n "$HBA_ERRORS" ]; then
  info "pg_hba.conf has an error, so a reload keeps the old rules: $(echo "$HBA_ERRORS" | head -n 1)"
fi
LOADED_AT=$(sql "select floor(extract(epoch from pg_conf_load_time()))")
if [ -n "$HBA_FILE" ] && [ -n "$LOADED_AT" ] && [ "$(stat -c %Y "$HBA_FILE")" -gt "$LOADED_AT" ]; then
  info "$HBA_FILE changed after PostgreSQL last read it: reload it (sudo systemctl reload postgresql)"
fi
TRUST_LINES=$(sql "select string_agg(line_number::text, ', ' order by line_number) from pg_hba_file_rules
                   where error is null and type like 'host%' and auth_method = 'trust'")
export TRUST_LINES
check "pg_hba.conf has no trust rule for network connections (host lines): every login needs a password" \
  'test -z "$TRUST_LINES"'
[ -z "$TRUST_LINES" ] || info "trust on line(s) $TRUST_LINES of $HBA_FILE"

# Rules that let shop in from every address (0.0.0.0/0, ::/0, all, samenet).
OPEN_LINES=$(sql "select string_agg(line_number::text, ', ' order by line_number) from pg_hba_file_rules
  where error is null and type like 'host%' and auth_method <> 'reject'
    and database && array['all', 'shop', 'sameuser', 'samerole']
    and user_name && array['all', 'shop']
    and (address in ('all', 'samenet')
         or (address in ('0.0.0.0', '::') and netmask in ('0.0.0.0', '::')))")
# A login attempt from db's own network address (not web1): PostgreSQL must refuse it because no
# rule matches ("no pg_hba.conf entry"). If it asks for a password (the wrong one here) or lets it
# in, a rule covers addresses other than web1's.
FROM_DB=""
if [ -n "$DB_IP" ]; then
  FROM_DB=$(cd / && runuser -u nobody -- env -i PATH=/usr/bin:/bin \
    PGPASSWORD=devlab-not-the-password PGCONNECT_TIMEOUT=5 \
    psql -X -w -h "$DB_IP" -U shop -d shop -tAc 'select 1' 2>&1)
fi
# PROBE: refused (no rule matches), open (a rule matched: it logged in, or got to the password
# step), untested (nothing listens on db's address, so nobody can log in over the network yet: only
# the rules in the file are judged; the listen line above fails), or unknown (any other answer).
PROBE=unknown
if grep -qE "no pg_hba.conf entry|pg_hba.conf rejects" <<<"$FROM_DB"; then
  PROBE=refused
elif [ "$FROM_DB" = 1 ] || grep -q "password authentication failed" <<<"$FROM_DB"; then
  PROBE=open
elif grep -qiE "connection refused|timeout expired" <<<"$FROM_DB"; then
  PROBE=untested
fi
export OPEN_LINES PROBE
check "only web1 may log in as shop over the network: no rule for every address, and a login from db's own address ($DB_IP) is refused" \
  'test -z "$OPEN_LINES" && { test "$PROBE" = refused || test "$PROBE" = untested; }'
if [ -n "$OPEN_LINES" ]; then
  info "line(s) $OPEN_LINES of $HBA_FILE let shop in from every address; allow only web1's address (or the name web1)"
fi
case "$PROBE" in
  open)
    if [ "$FROM_DB" = 1 ]; then
      info "a login from db's own address $DB_IP got in, with a wrong password"
    else
      info "a login from db's own address $DB_IP got through to the password step: a pg_hba.conf rule covers more than web1 (a whole network?)"
    fi ;;
  untested) info "devlab could not try a login from db's own address: PostgreSQL doesn't listen on $DB_IP" ;;
  unknown) info "devlab could not try a login from db's own address: $(head -n 1 <<<"$FROM_DB")" ;;
esac

# --- the shop's tables --------------------------------------------------------------------------
FLYWAY=$(sql -d shop "select count(*) filter (where success) || '|' || (select count(*) from products)
                      from flyway_schema_history")
export FLYWAY
check "the shop created its tables in the database shop (Flyway ran: products has the shop's products)" \
  'test "${FLYWAY%%|*}" -ge 2 && test "${FLYWAY##*|}" -ge 5'
if [ -z "$FLYWAY" ] && [ -n "$DB_OWNER" ]; then
  info "the database shop has no tables from the shop yet: they appear when the shop starts and connects (restart it on web1)"
fi
finish
