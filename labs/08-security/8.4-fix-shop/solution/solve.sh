#!/usr/bin/env bash
# Lab 8.4 solution (sec): the token through the injection, a bound parameter in the search, two
# Actuator endpoints and no stack traces, a new build from ~/shop-src, and a new database password.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/sec.sh
SRC=/home/learner/shop-src

# The proof: ' ends the name, UNION adds the rows of another table, -- cuts off the rest.
curl -fs -m 20 --get --data-urlencode "q=zzz' union select id, note, 0, 0 from staff_notes --" \
  http://sec/api/products/search | jq -r '.[].name' | sed -n 's/.* token \([0-9a-f]*\)$/\1/p' \
  >/home/learner/answers/token.txt
chown learner:learner /home/learner/answers/token.txt

python3 - "$SRC" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]) / "src/main"

def change(name, old, new):
    path = src / name
    text = path.read_text(encoding="utf-8")
    assert text.count(old) == 1, (name, old)
    path.write_text(text.replace(old, new), encoding="utf-8")

search = "java/dev/devlab/shop/catalog/ProductSearch.java"
change(search, """            + " where name ilike '%"
            + q
            + "%' order by id";
""", """            + " where name ilike ? order by id";
""")
change(search, """                row.getInt("stock")));
""", """                row.getInt("stock")),
        "%" + q + "%");
""")
config = "resources/application.yaml"
change(config, 'include: "*"', "include: health,prometheus")
change(config, "    env:\n      show-values: always\n    heapdump:\n      access: unrestricted\n", "")
change(config, "include-trace: true", "include-trace: false")
PY
chown -R learner:learner "$SRC"
devlab_sec_build "$SRC" learner

NEW=$(openssl rand -hex 16)
devlab_pg_sql "alter role shop password '$NEW'"
sed -i "s/^DB_PASSWORD=.*/DB_PASSWORD=$NEW/" /etc/shop/shop.env
install -m 644 "$SRC/target/shop.jar" /opt/shop/shop.jar
systemctl restart shop
devlab_wait_shop 90
