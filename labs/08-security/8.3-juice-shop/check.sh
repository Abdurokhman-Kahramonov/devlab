#!/usr/bin/env bash
# Lab 8.3 check (sec). The flags are worked out here from setup's CTF key, exactly as Juice Shop makes
# them (HMAC-SHA1 of the challenge's name), and compared line by line with ~/answers/flags.txt. Juice
# Shop is not asked what was solved: its progress lives in its memory and a restart empties it. The
# learner's file is read only as data (Python, below); only 0/1 results reach check(). Changes
# nothing, so Check can be clicked again.
# shellcheck disable=SC2016 # check commands expand later, in check()
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/sec.sh

LAB=8.3-juice-shop
STATE=/var/lib/devlab/$LAB
FLAGS=/home/learner/answers/flags.txt
CHALLENGES=("Login Admin" "View Basket" "Confidential Document" "Password Strength" "Error Handling")

KEY=$(cat "$STATE/key" 2>/dev/null)
if ! [[ $KEY =~ ^[0-9a-f]{32}$ ]]; then
  check "devlab's notes from setup are there (click Reset to make them again)" 'false'
  finish
fi

# --- Juice Shop still runs ------------------------------------------------------------------------
RUNS=0
systemctl is-active --quiet juice-shop && devlab_juice_wait 30 && RUNS=1
WALLS=0
[ "$RUNS" = 1 ] && devlab_juice_walls 2>/dev/null && WALLS=1
check "Juice Shop still runs, answers on port 3000 and is still closed in" "[ $RUNS = 1 ] && [ $WALLS = 1 ]"
if [ "$RUNS" = 0 ]; then
  info "start it again with: sudo systemctl restart juice-shop (your flags stay valid; its Score Board starts empty)"
elif [ "$WALLS" = 0 ]; then
  info "devlab's walls around Juice Shop are not as setup left them (its network, or the first firewall rules): sudo systemctl restart devlab-juice-firewall juice-shop puts them back (your flags stay valid)"
fi

# --- the flags --------------------------------------------------------------------------------------
if [ ! -f "$FLAGS" ]; then
  for name in "${CHALLENGES[@]}"; do
    check "$name: its flag is in ~/answers/flags.txt with the right OWASP Top 10:2025 category" 'false'
  done
  info "write ~/answers/flags.txt on sec: one line per challenge, the flag first, then the category"
  finish
fi

ARGS=()
for name in "${CHALLENGES[@]}"; do
  ARGS+=("$name" "$(devlab_juice_flag "$name" "$KEY")")
done

# One result line per challenge: "<name>|ok|" or "<name>|missing|" or "<name>|category|<what the
# line names>", then "foreign|<count>|<line numbers>" for flags that this setup never made.
RESULTS=$(python3 - "$FLAGS" "$STATE" "${ARGS[@]}" <<'PY' 2>/dev/null
import hashlib, hmac, pathlib, re, sys

path, state, args = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3:]
expected = dict(zip(args[0::2], args[1::2]))

# Category names, normalised (lower case, words only), to a key. OWASP Top 10:2025 first, then
# Juice Shop's own categories, so that a line naming a wrong one is caught too.
NAMES = {
    "broken access control": "A01 Broken Access Control",
    "security misconfiguration": "A02 Security Misconfiguration",
    "software supply chain failures": "A03 Software Supply Chain Failures",
    "supply chain failures": "A03 Software Supply Chain Failures",
    "cryptographic failures": "A04 Cryptographic Failures",
    "injection": "A05 Injection",
    "insecure design": "A06 Insecure Design",
    "authentication failures": "A07 Authentication Failures",
    "software or data integrity failures": "A08 Software or Data Integrity Failures",
    "software and data integrity failures": "A08 Software or Data Integrity Failures",
    "integrity failures": "A08 Software or Data Integrity Failures",
    "security logging and alerting failures": "A09 Security Logging and Alerting Failures",
    "logging and alerting failures": "A09 Security Logging and Alerting Failures",
    "logging and monitoring failures": "A09 Security Logging and Alerting Failures",
    "mishandling of exceptional conditions": "A10 Mishandling of Exceptional Conditions",
    "exceptional conditions": "A10 Mishandling of Exceptional Conditions",
    "sensitive data exposure": "Sensitive Data Exposure",
    "broken authentication": "Broken Authentication",
    "broken anti automation": "Broken Anti Automation",
    "cryptographic issues": "Cryptographic Issues",
    "improper input validation": "Improper Input Validation",
    "insecure deserialization": "Insecure Deserialization",
    "miscellaneous": "Miscellaneous",
    "observability failures": "Observability Failures",
    "security through obscurity": "Security through Obscurity",
    "unvalidated redirects": "Unvalidated Redirects",
    "vulnerable components": "Vulnerable Components",
    "xss": "XSS",
    "cross site scripting": "XSS",
    "xxe": "XXE",
}
CODES = {str(i): v for i, v in enumerate(
    [None, "A01 Broken Access Control", "A02 Security Misconfiguration",
     "A03 Software Supply Chain Failures", "A04 Cryptographic Failures", "A05 Injection",
     "A06 Insecure Design", "A07 Authentication Failures",
     "A08 Software or Data Integrity Failures", "A09 Security Logging and Alerting Failures",
     "A10 Mishandling of Exceptional Conditions"]) if v}
# What counts for each challenge: its 2025 category, and Juice Shop's own name for it.
RIGHT = {
    "Login Admin": {"A05 Injection"},
    "View Basket": {"A01 Broken Access Control"},
    "Confidential Document": {"A02 Security Misconfiguration", "Sensitive Data Exposure"},
    "Password Strength": {"A07 Authentication Failures", "Broken Authentication"},
    "Error Handling": {"A10 Mishandling of Exceptional Conditions", "A02 Security Misconfiguration"},
}

def plain(text):
    # One plural s off, but not from "xss" or "access".
    words = re.findall(r"[a-z0-9]+", text.lower())
    return " " + " ".join(re.sub(r"(?<=[^s])s$", "", w) for w in words) + " "

def categories(text):
    # The codes of older editions (A03:2021) mean other categories, so then only the name counts.
    old = re.search(r"20(0|1|21)", text)
    words = plain(text)
    found = set()
    # Longest names first; each match is taken out, so "authentication failures" inside
    # "identification and authentication failures" counts once.
    for name in sorted(NAMES, key=len, reverse=True):
        if plain(name) in words:
            found.add(NAMES[name])
            words = words.replace(plain(name), " ")
    for code in re.findall(r" a0?(10|[1-9])(?= )", "" if old else words):
        found.add(CODES[code])
    # "BrokenAccessControl" is three words; only tried when nothing was found as written.
    split = re.sub(r"([a-z])([A-Z])", r"\1 \2", text)
    if not found and split != text:
        return categories(split)
    return found

with open(path, encoding="utf-8", errors="replace") as f:
    lines = f.read(65536).splitlines()
mine = {flag: name for name, flag in expected.items()}
# The flags of Juice Shop's other challenges, with this setup's key: not asked for, but not wrong.
key = (state / "key").read_text().strip().encode()
others = {hmac.new(key, name.encode(), hashlib.sha1).hexdigest()
          for name in (state / "challenges").read_text(encoding="utf-8").splitlines()}
seen, foreign = {name: [] for name in expected}, []
for number, line in enumerate(lines, 1):
    flags = re.findall(r"(?<![0-9a-f])[0-9a-f]{40}(?![0-9a-f])", line.lower())
    rest = re.sub(r"[0-9a-fA-F]{40}", " ", line)
    for flag in flags:
        if flag in mine:
            seen[mine[flag]].append(categories(rest))
        elif flag not in others:
            foreign.append(str(number))
for name in expected:
    if not seen[name]:
        print(f"{name}|missing|")
    elif all(found and found <= RIGHT[name] for found in seen[name]):
        print(f"{name}|ok|")
    else:
        named = sorted(set().union(*seen[name]))
        print(f"{name}|category|{', '.join(named) if named else 'no category'}")
print(f"foreign|{len(foreign)}|{' '.join(foreign[:10])}")
PY
)

for name in "${CHALLENGES[@]}"; do
  line=$(grep -F "$name|" <<<"$RESULTS" | head -n 1)
  state=$(cut -d'|' -f2 <<<"$line")
  OK=0
  [ "$state" = ok ] && OK=1
  check "$name: its flag is in ~/answers/flags.txt with the right OWASP Top 10:2025 category" "[ $OK = 1 ]"
  case "$state" in
    ok) ;;
    missing) info "no line has this setup's flag of $name: solve it and copy the flag from the green message. Already solved? With a Juice Shop page open, show the message again: curl -G --data-urlencode 'challenge=$name' http://sec:3000/rest/repeat-notification" ;;
    category) info "the line with the flag of $name names: $(cut -d'|' -f3 <<<"$line"); that is not the category of this challenge (write one category, on the same line as its flag)" ;;
    *) info "devlab could not read ~/answers/flags.txt" ;;
  esac
done

FOREIGN=$(grep '^foreign|' <<<"$RESULTS" | cut -d'|' -f2)
check "every flag in ~/answers/flags.txt comes from this setup" "[ '${FOREIGN:-x}' = 0 ]"
if [ -n "$FOREIGN" ] && [ "$FOREIGN" != 0 ]; then
  info "line(s) $(grep '^foreign|' <<<"$RESULTS" | cut -d'|' -f3) hold a flag that this setup never made (another computer, an earlier Start, the example of the task, or a typo)"
fi
finish
