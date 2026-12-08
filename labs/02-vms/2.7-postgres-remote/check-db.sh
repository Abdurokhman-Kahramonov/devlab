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
# pg_hba.conf can include other files; pg_hba_file_rules lists the rules of all of them.
LOADED_AT=$(sql "select floor(extract(epoch from pg_conf_load_time()))")
HBA_FILES=$( { echo "$HBA_FILE"; sql "select distinct file_name from pg_hba_file_rules"; } | sort -u)
if [ -n "$LOADED_AT" ]; then
  while read -r f; do
    if [ -f "$f" ] && [ "$(stat -c %Y "$f")" -gt "$LOADED_AT" ]; then
      info "$f changed after PostgreSQL last read it: reload it (sudo systemctl reload postgresql)"
    fi
  done <<<"$HBA_FILES"
fi
# "file:line" of the rules found, e.g. "/etc/postgresql/16/main/pg_hba.conf:98".
hba_lines() {
  sql "select string_agg(file_name || ':' || line_number, ', ' order by rule_number)
       from pg_hba_file_rules where error is null and type like 'host%' and $1"
}
TRUST_LINES=$(hba_lines "auth_method = 'trust'")
export TRUST_LINES
check "pg_hba.conf has no trust rule for network connections (host lines): every login needs a password" \
  'test -z "$TRUST_LINES"'
[ -z "$TRUST_LINES" ] || info "trust on: $TRUST_LINES"

# Rules that let shop in from more than one address: every address (0.0.0.0/0, ::/0, all,
# samenet) or a whole network (any mask but /32, or /128 for IPv6). Loopback rules don't count.
OPEN_LINES=$(hba_lines "auth_method <> 'reject'
    and database && array['all', 'shop', 'sameuser', 'samerole']
    and user_name && array['all', 'shop']
    and (address in ('all', 'samenet')
         or (netmask is not null
             and netmask not in ('255.255.255.255', 'ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff')
             and address not like '127.%' and address <> '::1'))")
# Login attempts from db's own network address (not web1): PostgreSQL must refuse them because no
# rule matches ("no pg_hba.conf entry"). If one asks for a password (the wrong one here) or gets
# in, a rule covers addresses other than web1's. Once without and once with SSL: hostssl and
# hostnossl rules match only one of the two. (psql's default, sslmode=prefer, would try SSL first
# and then without, and print both answers.)
probe() {
  [ -n "$DB_IP" ] || return 0
  (cd / && runuser -u nobody -- env -i PATH=/usr/bin:/bin \
    PGPASSWORD=devlab-not-the-password PGCONNECT_TIMEOUT=5 \
    psql -X -w -tAc 'select 1' "host=$DB_IP user=shop dbname=shop sslmode=$1" 2>&1)
}
# Each answer is: refused (no rule matches), open (a rule matched: it logged in, or got to the
# password step), nossl (the server has SSL turned off, so an SSL login can't happen at all),
# untested (nothing listens on db's address: only the rules in the file are judged; the listen line
# above fails), or unknown (any other answer).
classify() {
  if [ "$1" = 1 ] || grep -q "password authentication failed" <<<"$1"; then
    echo open
  elif grep -qE "no pg_hba.conf entry|pg_hba.conf rejects" <<<"$1"; then
    echo refused
  elif grep -q "server does not support SSL" <<<"$1"; then
    echo nossl
  elif grep -qiE "connection refused|timeout expired" <<<"$1"; then
    echo untested
  else
    echo unknown
  fi
}
FROM_DB_PLAIN=$(probe disable)
FROM_DB_SSL=$(probe require)
PLAIN=$(classify "$FROM_DB_PLAIN")
SSL=$(classify "$FROM_DB_SSL")
# PROBE: open if either got through; refused if both were refused (or SSL is off and the plain
# one was refused); untested if nothing listens; unknown otherwise.
if [ "$PLAIN" = open ] || [ "$SSL" = open ]; then
  PROBE=open
elif [ "$PLAIN" = refused ] && { [ "$SSL" = refused ] || [ "$SSL" = nossl ]; }; then
  PROBE=refused
elif [ "$PLAIN" = untested ]; then
  PROBE=untested
else
  PROBE=unknown
fi
export OPEN_LINES PROBE
check "only web1 may log in as shop over the network: no rule for every address or a whole network, and logins from db's own address ($DB_IP) are refused, with and without SSL" \
  'test -z "$OPEN_LINES" && { test "$PROBE" = refused || test "$PROBE" = untested; }'
if [ -n "$OPEN_LINES" ]; then
  info "these rules let shop in from more addresses than web1's: $OPEN_LINES. Allow only web1's own address (/32) or the name web1"
fi
case "$PROBE" in
  open)
    for kind in PLAIN SSL; do
      [ "${!kind}" = open ] || continue
      if [ "$kind" = SSL ]; then how="with SSL" out=$FROM_DB_SSL; else how="without SSL" out=$FROM_DB_PLAIN; fi
      if [ "$out" = 1 ]; then
        info "a login from db's own address $DB_IP $how got in, with a wrong password"
      else
        info "a login from db's own address $DB_IP $how got through to the password step: a pg_hba.conf rule covers more than web1 (a whole network?)"
      fi
    done ;;
  untested) info "devlab could not try a login from db's own address: PostgreSQL doesn't listen on $DB_IP" ;;
  unknown)
    for out in "$FROM_DB_PLAIN" "$FROM_DB_SSL"; do
      case "$(classify "$out")" in
        refused | nossl) ;;
        *) info "devlab could not try a login from db's own address: $(head -n 1 <<<"$out")" ;;
      esac
    done ;;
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
