#!/usr/bin/env bash
# devlab helpers for the `gitlab` VM (lab 5.6), installed at /opt/devlab/lib/gitlab.sh: GitLab CE set
# up for little memory (D45), one runner whose jobs run on the VM itself, and the service `hello` that
# the lab deploys to. vms/gitlab-cloud-init.yaml runs devlab_gitlab_provision once; every download is
# checked against a pinned SHA-256 (D49). Every step returns on failure by itself.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/hello-repo.sh"

# Pinned versions (2026-12-16). Bump by PR.
DEVLAB_GITLAB_VERSION=19.6.4-ce.0
DEVLAB_GITLAB_SHA256_amd64=1032c6cdc175bc6e6bdca46c3f5b9ff382cdf4134607357facbaff36ecfce431
DEVLAB_GITLAB_SHA256_arm64=8829f539382a094c70a6aac5b5e16c7c82da2cfd15ab02879a54c788c58c76c6
DEVLAB_GITLAB_RUNNER_VERSION=19.6.2
DEVLAB_GITLAB_RUNNER_SHA256_amd64=2288d49607e3593ca2494c2e790d13d5bdfe52da9f7be2526269e801d5691e4c
DEVLAB_GITLAB_RUNNER_SHA256_arm64=f5c16c4b965b87b0a1ca87f677c076cb76b2e98538597d2b0d5ff4c32582f91b

DEVLAB_GITLAB_URL=http://gitlab
DEVLAB_GITLAB_STATE=/var/lib/devlab/gitlab
DEVLAB_GITLAB_PROJECT=acme%2Fhello
export DEVLAB_GITLAB_URL DEVLAB_GITLAB_PROJECT

# GitLab's own nginx gets the rule of devlab_guard (guard.sh, D51). In gitlab.rb's '...', a backslash
# before a digit stays as it is.
DEVLAB_GITLAB_GUARD="nginx['custom_gitlab_server_config'] = 'set \$who \"\$remote_addr \$server_addr \$host\"; if (\$who !~ \"$DEVLAB_GUARD_INSIDE|$DEVLAB_GUARD_ADDRESS\") { return 403; }'"

# devlab_gitlab_log <lines>: the end of its log on stderr, without the password and the token of this
# VM: devlab writes it into a job log on the host, which people paste into bug reports.
devlab_gitlab_log() {
  local text secret
  text=$(tail -n "$1" /var/log/devlab-gitlab.log)
  for secret in "$DEVLAB_GITLAB_STATE/root-password" "$DEVLAB_GITLAB_STATE/token"; do
    if [ -s "$secret" ]; then text=${text//"$(cat "$secret")"/***}; fi
  done
  printf '%s\n' "$text" >&2
}

# devlab_gitlab_guard: the same for VMs created by devlab 0.5.0. Nothing to do in newer ones.
devlab_gitlab_guard() {
  if devlab_guard_test "$DEVLAB_GITLAB_URL/" 2>/dev/null; then return 0; fi
  echo "Protecting GitLab's pages from other websites (a minute or two)..."
  sed -i '/custom_gitlab_server_config/d' /etc/gitlab/gitlab.rb || return 1
  printf '%s\n' "$DEVLAB_GITLAB_GUARD" >>/etc/gitlab/gitlab.rb || return 1
  # GitLab goes on without it if that fails; devlab_guard_test tells.
  gitlab-ctl reconfigure >>/var/log/devlab-gitlab.log 2>&1 || devlab_gitlab_log 20
  devlab_gitlab_wait 300 || return 1
  devlab_guard_test "$DEVLAB_GITLAB_URL/" || true
}

# devlab_gitlab_provision: everything, once, from cloud-init.
devlab_gitlab_provision() {
  grep -qE '[[:space:]]gitlab$' /etc/hosts || echo '127.0.0.1 gitlab' >>/etc/hosts
  devlab_apt_install --no-upgrade git jq perl openssh-server || return 1
  devlab_go_install || return 1
  devlab_gitlab_install || return 1
  devlab_gitlab_accounts || return 1
  devlab_gitlab_runner || return 1
  devlab_gitlab_target
}

# devlab_gitlab_fetch <url> <sha256> <file>: for a file of 1 GB: a broken download goes on where it
# stopped, as long as it makes progress.
devlab_gitlab_fetch() {
  local try
  echo "Downloading ${1##*/} (about 1 GB)..."
  for try in 1 2 3 4 5 6; do
    if curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 20 --speed-limit 10000 \
      --speed-time 60 -C - -o "$3" "$1"; then
      break
    fi
    if [ "$try" = 6 ]; then return 1; fi
    sleep 5
  done
  if ! echo "$2  $3" | sha256sum -c --quiet - >/dev/null 2>&1; then
    rm -f "$3"
    echo "devlab: ${1##*/} does not match its pinned SHA-256; refusing it" >&2
    return 1
  fi
}

devlab_gitlab_install() {
  local arch sha deb=/var/cache/devlab/gitlab-ce.deb
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
  amd64) sha=$DEVLAB_GITLAB_SHA256_amd64 ;;
  arm64) sha=$DEVLAB_GITLAB_SHA256_arm64 ;;
  *)
    echo "devlab: no GitLab for $arch" >&2
    return 1
    ;;
  esac
  install -d -m 755 "${deb%/*}" || return 1
  install -d -m 700 "$DEVLAB_GITLAB_STATE" || return 1
  devlab_gitlab_fetch "https://packages.gitlab.com/gitlab/gitlab-ce/ubuntu/noble/pool/main/g/gitlab-ce/gitlab-ce_${DEVLAB_GITLAB_VERSION}_$arch.deb" \
    "$sha" "$deb" || return 1
  (umask 077 && openssl rand -hex 20 >"$DEVLAB_GITLAB_STATE/root-password") || return 1
  install -d -m 775 /etc/gitlab || return 1
  # Settings for little memory: https://docs.gitlab.com/omnibus/settings/memory_constrained_envs/
  # The file has to be there before the package is installed; without EXTERNAL_URL the package
  # doesn't configure itself, devlab does it one step later.
  (umask 077 && cat >/etc/gitlab/gitlab.rb) <<RUBY || return 1
external_url '$DEVLAB_GITLAB_URL'
gitlab_rails['initial_root_password'] = '$(cat "$DEVLAB_GITLAB_STATE/root-password")'
gitlab_rails['store_initial_root_password'] = false
gitlab_rails['usage_ping_enabled'] = false
gitlab_rails['gitlab_email_enabled'] = false
gitlab_rails['env'] = { 'MALLOC_CONF' => 'dirty_decay_ms:1000,muzzy_decay_ms:1000' }
puma['worker_processes'] = 0
sidekiq['concurrency'] = 10
gitaly['env'] = { 'MALLOC_CONF' => 'dirty_decay_ms:1000,muzzy_decay_ms:1000', 'GITALY_COMMAND_SPAWN_MAX_PARALLEL' => '2' }
postgresql['shared_buffers'] = '256MB'
prometheus_monitoring['enable'] = false
gitlab_kas['enable'] = false
registry['enable'] = false
letsencrypt['enable'] = false
$DEVLAB_GITLAB_GUARD
RUBY
  # The log of the configuration is for root only, like the settings in it.
  (umask 077 && : >/var/log/devlab-gitlab.log) || return 1
  echo "Installing GitLab..."
  apt-get install -y -q "$deb" >>/var/log/devlab-gitlab.log 2>&1 || { devlab_gitlab_log 20; return 1; }
  rm -f "$deb"
  echo "Configuring GitLab (several minutes)..."
  gitlab-ctl reconfigure >>/var/log/devlab-gitlab.log 2>&1 || { devlab_gitlab_log 40; return 1; }
  devlab_gitlab_wait 300 && devlab_guard_test "$DEVLAB_GITLAB_URL/"
}

# devlab_gitlab_wait <seconds>: until GitLab answers questions, not only the web server.
devlab_gitlab_wait() {
  local deadline=$((SECONDS + $1))
  until curl -fs -m 10 -o /dev/null "$DEVLAB_GITLAB_URL/-/readiness"; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "devlab: GitLab doesn't answer:" >&2
      gitlab-ctl status >&2
      systemctl list-jobs --no-pager 2>&1 | head -n 10 >&2
      journalctl -u gitlab-runsvdir -b -n 10 --no-pager >&2
      return 1
    fi
    sleep 2
  done
}

# devlab_gitlab_accounts: an administrator's token for setup and checks, the user learner, and no
# sign-up. Inside GitLab's own console, because the API wants a token first.
devlab_gitlab_accounts() {
  local token
  token=glpat-$(openssl rand -hex 10) || return 1
  (umask 077 && printf '%s' "$token" >"$DEVLAB_GITLAB_STATE/token") || return 1
  (
    umask 077
    cat >"$DEVLAB_GITLAB_STATE/accounts.rb" <<RUBY
root = User.find_by_username!('root')
token = root.personal_access_tokens.create!(name: 'devlab', scopes: %w[api write_repository admin_mode sudo],
  expires_at: 360.days.from_now)
token.set_token('$token')
token.save!
ApplicationSetting.current.update!(signup_enabled: false, auto_devops_enabled: false,
  version_check_enabled: false)
user = Users::CreateService.new(root, username: 'learner', name: 'Learner', email: 'learner@gitlab.invalid',
  password: SecureRandom.hex(16), skip_confirmation: true,
  organization_id: Organizations::Organization.first.id).execute
user = user.payload[:user] if user.respond_to?(:payload)
raise user.errors.full_messages.join(', ') unless user.persisted?
# Public on purpose (D43), and too simple for GitLab's own rules.
user.password = user.password_confirmation = '$DEVLAB_GITEA_LEARNER_PASSWORD'
user.password_automatically_set = false
user.password_expires_at = nil
user.save!(validate: false)
puts 'accounts ready'
RUBY
  ) || return 1
  chown git "$DEVLAB_GITLAB_STATE" "$DEVLAB_GITLAB_STATE/accounts.rb" || return 1
  gitlab-rails runner "$DEVLAB_GITLAB_STATE/accounts.rb" >>/var/log/devlab-gitlab.log 2>&1 ||
    { devlab_gitlab_log 20; return 1; }
  rm -f "$DEVLAB_GITLAB_STATE/accounts.rb"
  chown root "$DEVLAB_GITLAB_STATE"
}

# devlab_gitlab_token_renew: GitLab allows no token that lives longer than a year, and the VM's
# snapshot `clean` may get older than that. Nothing to do while the token works.
devlab_gitlab_token_renew() {
  local token file=$DEVLAB_GITLAB_STATE/renew.rb
  if devlab_gitlab_api GET /user >/dev/null 2>&1; then return 0; fi
  echo "Renewing the checks' login to GitLab (about a minute)..."
  token=glpat-$(openssl rand -hex 10) || return 1
  (
    umask 077
    cat >"$file" <<RUBY
root = User.find_by_username!('root')
token = root.personal_access_tokens.create!(name: 'devlab', scopes: %w[api write_repository admin_mode sudo],
  expires_at: 360.days.from_now)
token.set_token('$token')
token.save!
RUBY
  ) || return 1
  chown git "$DEVLAB_GITLAB_STATE" "$file" || return 1
  gitlab-rails runner "$file" >>/var/log/devlab-gitlab.log 2>&1 || return 1
  rm -f "$file"
  chown root "$DEVLAB_GITLAB_STATE" || return 1
  (umask 077 && printf '%s' "$token" >"$DEVLAB_GITLAB_STATE/token") || return 1
  devlab_gitlab_api GET /user >/dev/null
}

# devlab_gitlab_api <METHOD> <path> [JSON]: GitLab's API as root (the administrator). The token goes
# in through a file descriptor, so it isn't visible in the process list.
devlab_gitlab_api() {
  local method=$1 path=$2
  local -a data=()
  if [ $# -ge 3 ]; then data=(-H 'Content-Type: application/json' --data-binary "$3"); fi
  curl -fsS -g -m 60 -X "$method" "${data[@]}" \
    -K <(printf 'header = "PRIVATE-TOKEN: %s"\n' "$(cat "$DEVLAB_GITLAB_STATE/token")") \
    "$DEVLAB_GITLAB_URL/api/v4$path"
}

# devlab_gitlab_git <dir> <git args...>: git as root (the administrator).
devlab_gitlab_git() {
  local dir=$1
  shift
  # shellcheck disable=SC2016 # git runs the helper later
  DEVLAB_TOKEN=$(cat "$DEVLAB_GITLAB_STATE/token") git -C "$dir" -c credential.helper= \
    -c credential.helper='!f() { echo username=root; echo "password=$DEVLAB_TOKEN"; }; f' "$@"
}

# devlab_gitlab_runner: one runner for all projects. Jobs run on the VM as the user gitlab-runner
# (as D46 for Gitea).
devlab_gitlab_runner() {
  local arch sha token
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
  amd64) sha=$DEVLAB_GITLAB_RUNNER_SHA256_amd64 ;;
  arm64) sha=$DEVLAB_GITLAB_RUNNER_SHA256_arm64 ;;
  *)
    echo "devlab: no GitLab runner for $arch" >&2
    return 1
    ;;
  esac
  devlab_k8s_fetch "https://gitlab-runner-downloads.s3.amazonaws.com/v$DEVLAB_GITLAB_RUNNER_VERSION/binaries/gitlab-runner-linux-$arch" \
    "$sha" /usr/local/bin/gitlab-runner || return 1
  chmod 755 /usr/local/bin/gitlab-runner || return 1
  # An empty skeleton: Ubuntu's .bash_logout ends jobs of this executor with an error.
  id gitlab-runner &>/dev/null || useradd --system --create-home --skel /dev/null \
    --home-dir /var/lib/gitlab-runner --shell /bin/bash gitlab-runner || return 1
  install -d -m 700 /etc/gitlab-runner || return 1
  token=$(devlab_gitlab_api POST /user/runners \
    '{"runner_type":"instance_type","description":"gitlab","run_untagged":true}' | jq -r .token) || return 1
  (umask 077 && cat >/etc/gitlab-runner/config.toml) <<TOML || return 1
concurrent = 2
check_interval = 1

[[runners]]
  name = "gitlab"
  url = "$DEVLAB_GITLAB_URL"
  token = "$token"
  executor = "shell"
  environment = ["GOTOOLCHAIN=local"]
TOML
  cat >/etc/systemd/system/gitlab-runner.service <<'UNIT' || return 1
[Unit]
Description=GitLab runner
After=network.target gitlab-runsvdir.service

[Service]
ExecStart=/usr/local/bin/gitlab-runner run --config /etc/gitlab-runner/config.toml --working-directory /var/lib/gitlab-runner --service gitlab-runner --user gitlab-runner
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload && systemctl enable --now gitlab-runner >/dev/null 2>&1
}

# devlab_gitlab_target: the app `hello` as a service on port 8090, and `deploy-hello`, the only thing
# that the pipeline's user may do as root.
devlab_gitlab_target() {
  id hello &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin hello || return 1
  install -d -m 755 /srv/hello || return 1
  cat >/etc/systemd/system/hello.service <<'UNIT' || return 1
[Unit]
Description=hello, the greeting app (production)
After=network.target

[Service]
User=hello
Environment=PORT=8090
EnvironmentFile=/srv/hello/version
ExecStart=/srv/hello/hello
Restart=on-failure

[Install]
WantedBy=multi-user.target
UNIT
  cat >/usr/local/bin/deploy-hello <<'SCRIPT' || return 1
#!/usr/bin/env bash
# deploy-hello <program> <version>: puts a new version of hello on production and waits until it
# answers. Pipelines call it with sudo.
set -euo pipefail
if [ $# -ne 2 ] || [ ! -f "$1" ] || ! [[ $2 =~ ^[0-9A-Za-z._-]{1,64}$ ]]; then
  echo "usage: sudo deploy-hello <program> <version>" >&2
  exit 2
fi
# Read with the rights of whoever calls it: as root, this would publish any file of the server.
runuser -u "${SUDO_USER:-root}" -- cat -- "$1" >/srv/hello/hello.new
chmod 755 /srv/hello/hello.new
mv /srv/hello/hello.new /srv/hello/hello
printf 'APP_VERSION=%s\n' "$2" >/srv/hello/version
systemctl restart hello
for _ in $(seq 20); do
  if curl -fs -m 2 http://localhost:8090/ | grep -qF "$2"; then
    echo "hello $2 is live."
    exit 0
  fi
  sleep 0.5
done
echo "hello $2 doesn't answer." >&2
exit 1
SCRIPT
  chmod 755 /usr/local/bin/deploy-hello || return 1
  echo 'gitlab-runner ALL=(root) NOPASSWD: /usr/local/bin/deploy-hello' >/etc/sudoers.d/devlab-gitlab-runner || return 1
  chmod 440 /etc/sudoers.d/devlab-gitlab-runner && systemctl daemon-reload
}

# ---------------------------------------------------------------------------------------------
# The lab's project

# devlab_gitlab_remove <project id>: at once, not after GitLab's days of grace.
devlab_gitlab_remove() {
  local path deadline=$((SECONDS + 60))
  devlab_gitlab_api DELETE "/projects/$1" >/dev/null 2>&1
  # The first delete only marks it and gives it another name; the second one wants that name.
  while path=$(devlab_gitlab_api GET "/projects/$1" 2>/dev/null | jq -r .path_with_namespace); [ -n "$path" ]; do
    devlab_gitlab_api DELETE "/projects/$1?permanently_remove=true&full_path=$(jq -rn --arg p "$path" '$p | @uri')" >/dev/null 2>&1
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "devlab: GitLab doesn't remove $path" >&2
      return 1
    fi
    sleep 1
  done
}

# devlab_gitlab_group: the group acme with the learner as an owner. GitLab can't remove a group at
# once, so a reset keeps it and puts its settings back.
devlab_gitlab_group() {
  local user id
  # Access level 40: maintainers may push to main, also with force (a check takes its commits back).
  local settings='"name":"Acme Tea Co.","path":"acme","visibility":"public",
    "default_branch_protection_defaults":{"allowed_to_push":[{"access_level":40}],
    "allowed_to_merge":[{"access_level":40}],"allow_force_push":true}'
  user=$(devlab_gitlab_api GET '/users?username=learner' | jq '.[0].id') || return 1
  id=$(devlab_gitlab_api GET '/groups?per_page=100&top_level_only=true' |
    jq '[.[] | select(.path | test("^acme(-deletion_scheduled-[0-9]+)?$"))][0] // empty
      | if .marked_for_deletion_on then -.id else .id end') || return 1
  if [ -z "$id" ]; then
    id=$(devlab_gitlab_api POST /groups "{$settings}" | jq .id) || return 1
  else
    if [ "$id" -lt 0 ]; then
      id=${id#-}
      devlab_gitlab_api POST "/groups/$id/restore" >/dev/null || return 1
    fi
    devlab_gitlab_api PUT "/groups/$id" "{$settings}" >/dev/null || return 1
  fi
  devlab_gitlab_api DELETE "/groups/$id/members/$user" >/dev/null 2>&1
  devlab_gitlab_api POST "/groups/$id/members" "{\"user_id\":$user,\"access_level\":50}" >/dev/null || return 1
  echo "$id"
}

# devlab_gitlab_reset: no project left, the learner's folders empty.
devlab_gitlab_reset() {
  local id
  echo "Waiting for GitLab..."
  # It starts by itself after a boot, and this command fails while that is still going on. It is for a
  # GitLab that somebody has stopped; the next line tells whether it works. Once in CI (2026-12-20)
  # gitlab-runsvdir, which starts all of GitLab's parts, didn't run after a boot, and gitlab-ctl alone
  # can't start anything then. With --no-block, or this would wait for the rest of the boot.
  systemctl reset-failed gitlab-runsvdir >/dev/null 2>&1 || true
  systemctl start --no-block gitlab-runsvdir >/dev/null 2>&1 || true
  gitlab-ctl start >/dev/null 2>&1 || true
  devlab_gitlab_wait 300 || return 1
  devlab_gitlab_guard || return 1
  devlab_gitlab_token_renew || return 1
  systemctl enable --now gitlab-runner >/dev/null 2>&1 || return 1
  for id in $(devlab_gitlab_api GET '/projects?per_page=100&include_pending_delete=true' | jq '.[].id'); do
    devlab_gitlab_remove "$id" || return 1
  done
  systemctl disable --now hello >/dev/null 2>&1 || true
  rm -rf /home/learner/hello /home/learner/answers /home/learner/practice /home/learner/.git-credentials
  install -d -o learner -g learner -m 755 /home/learner/answers
}

# devlab_gitlab_publish <dir>: makes the folder the first commit of acme/hello, with the learner as an
# owner, and gives the learner a clone in ~/hello whose push needs no password.
devlab_gitlab_publish() {
  local dir=$1 group
  group=$(devlab_gitlab_group) || return 1
  devlab_gitlab_api POST /projects "{\"name\":\"hello\",\"namespace_id\":$group,\"visibility\":\"public\",
    \"default_branch\":\"main\"}" >/dev/null || return 1
  git init -q -b main "$dir" || return 1
  devlab_hello_commit "$dir" "The greeting app" || return 1
  devlab_gitlab_git "$dir" push -q -o ci.skip "$DEVLAB_GITLAB_URL/$DEVLAB_HELLO" main || return 1
  (umask 077 && printf 'http://learner:%s@gitlab\n' "$DEVLAB_GITEA_LEARNER_PASSWORD" \
    >/home/learner/.git-credentials) || return 1
  chown learner:learner /home/learner/.git-credentials || return 1
  sudo -iu learner bash -s <<'LEARNER' || return 1
set -e
git config --global user.name Learner
git config --global user.email learner@gitlab.invalid
git config --global credential.helper store
git config --global init.defaultBranch main
git config --global pull.rebase false
git clone -q http://gitlab/acme/hello ~/hello
LEARNER
}

# ---------------------------------------------------------------------------------------------
# Check helpers (D48), like hello-repo.sh's for Gitea. The check works on the branch
# devlab-check-… and on main; devlab_gitlab_check_cleanup takes everything back, also what an
# interrupted check left behind.

DEVLAB_GITLAB_CHECK=/var/lib/devlab/check-gitlab

# devlab_gitlab_project <METHOD> <path in the project's API> [JSON]
devlab_gitlab_project() {
  local method=$1 path=$2
  shift 2
  devlab_gitlab_api "$method" "/projects/$DEVLAB_GITLAB_PROJECT$path" "$@"
}

# devlab_gitlab_check_begin: a fresh clone in $DEVLAB_CHECK_DIR/hello, and what main, the pipelines
# and production look like now.
devlab_gitlab_check_begin() {
  devlab_hello_check_trap devlab_gitlab_check_cleanup
  DEVLAB_CHECK_DIR=$(mktemp -d) || return 1
  export DEVLAB_CHECK_DIR
  devlab_gitlab_git "$DEVLAB_CHECK_DIR" clone -q -c core.symlinks=false \
    "$DEVLAB_GITLAB_URL/$DEVLAB_HELLO" hello || return 1
  install -d -m 700 "$DEVLAB_GITLAB_CHECK" || return 1
  if [ -e /srv/hello/hello ]; then cp -p /srv/hello/hello /srv/hello/version "$DEVLAB_GITLAB_CHECK/" || return 1; fi
  devlab_gitlab_project GET '/pipelines?per_page=1' | jq '.[0].id // 0' >"$DEVLAB_GITLAB_CHECK/pipeline" || return 1
  git -C "$DEVLAB_CHECK_DIR/hello" rev-parse HEAD >"$DEVLAB_GITLAB_CHECK/head"
}

# devlab_gitlab_main_open: true if the check's commits can be taken back from main by force.
devlab_gitlab_main_open() {
  # No rule at all answers 404.
  ! devlab_gitlab_project GET /protected_branches/main 2>/dev/null | jq -e '.allow_force_push == false' >/dev/null
}

# devlab_gitlab_check_commit <commit>: true if the check has pushed this commit.
devlab_gitlab_check_commit() { grep -qxF -- "$1" "$DEVLAB_GITLAB_CHECK/commits" 2>/dev/null; }

# devlab_gitlab_check_cleanup: like devlab_hello_check_cleanup. Non-zero when main couldn't be put
# back (2: because of a rule); what to go back to stays in $DEVLAB_GITLAB_CHECK then.
devlab_gitlab_check_cleanup() {
  local state=$DEVLAB_GITLAB_CHECK
  if [ -n "$DEVLAB_CHECK_DIR" ]; then rm -rf "$DEVLAB_CHECK_DIR"; fi
  # With $?: a bare `return` in an EXIT trap gives the status from before the trap.
  if [ -s "$state/head" ]; then devlab_gitlab_restore || return $?; fi
  rm -rf "$state"
}

devlab_gitlab_restore() {
  local state=$DEVLAB_GITLAB_CHECK id dir head now commits
  head=$(cat "$state/head")
  devlab_gitlab_wait 120 >/dev/null 2>&1 || return 1
  for id in $(devlab_gitlab_project GET '/merge_requests?state=all&per_page=100' |
    jq '.[] | select(.source_branch | startswith("devlab-check-")) | .iid'); do
    devlab_gitlab_project DELETE "/merge_requests/$id" >/dev/null 2>&1
  done
  for id in $(devlab_gitlab_project GET '/repository/branches?search=^devlab-check-' | jq -r '.[].name'); do
    devlab_gitlab_project DELETE "/repository/branches/$id" >/dev/null 2>&1
  done
  now=$(devlab_gitlab_project GET /repository/branches/main | jq -r '.commit.id // empty')
  [ -n "$now" ] || return 1
  if [ "$now" != "$head" ]; then
    dir=$(mktemp -d) || return 1
    git init -q --bare "$dir"
    if ! devlab_gitlab_git "$dir" fetch -q "$DEVLAB_GITLAB_URL/$DEVLAB_HELLO" main 2>/dev/null; then
      rm -rf "$dir"
      return 1
    fi
    # Only the check's own commits may go (see devlab_hello_main_restore).
    if ! git -C "$dir" merge-base --is-ancestor "$head" FETCH_HEAD 2>/dev/null ||
      git -C "$dir" log --format='%an|%s' "$head..FETCH_HEAD" | grep -qv '^devlab|devlab check: '; then
      commits=$(git -C "$dir" log --format='%h %an|%s' "$head..FETCH_HEAD" 2>/dev/null |
        sed -n 's/^\([0-9a-f]*\) devlab|devlab check: .*/\1/p' | paste -sd " " -)
      if [ -n "$commits" ]; then
        info "An earlier check was interrupted, and its commits are on main under your newer ones. Take them out with: git pull && git revert --no-edit $commits && git push"
      fi
      rm -rf "$dir"
      return 0
    fi
    if ! devlab_gitlab_main_open; then
      rm -rf "$dir"
      return 2
    fi
    # The lease: only if nobody has pushed since the look at the commits above.
    devlab_gitlab_git "$dir" push -q --force-with-lease="refs/heads/main:$(git -C "$dir" rev-parse FETCH_HEAD)" \
      -o ci.skip "$DEVLAB_GITLAB_URL/$DEVLAB_HELLO" "$head:refs/heads/main" 2>/dev/null
    rm -rf "$dir"
    [ "$(devlab_gitlab_project GET /repository/branches/main | jq -r .commit.id)" = "$head" ] || return 1
    # ci.skip leaves a skipped pipeline, which appears a moment later.
    for _ in $(seq 15); do
      if [ "$(devlab_gitlab_project GET '/pipelines?per_page=1' | jq -r '.[0].status')" = skipped ]; then break; fi
      sleep 1
    done
  fi
  # The pipelines of the check's commits, and the skipped one.
  for id in $(devlab_gitlab_project GET '/pipelines?per_page=50' |
    jq --argjson last "$(cat "$state/pipeline")" --arg head "$head" \
      --arg commits "$(cat "$state/commits" 2>/dev/null)" '($commits | split("\n")) as $commits
        | .[] | select(.sha as $sha | .id > $last
          and (($commits | index($sha)) != null or ($sha == $head and .status == "skipped"))) | .id'); do
    devlab_gitlab_project POST "/pipelines/$id/cancel" >/dev/null 2>&1
    devlab_gitlab_project DELETE "/pipelines/$id" >/dev/null 2>&1
  done
  # Another version than the check's: the learner has deployed since an interrupted check.
  if [ -z "$DEVLAB_CHECK_OWN" ] &&
    ! devlab_gitlab_check_commit "$(sed -n 's/^APP_VERSION=//p' /srv/hello/version 2>/dev/null)"; then return 0; fi
  if [ ! -e "$state/hello" ]; then
    systemctl stop hello
    rm -f /srv/hello/hello /srv/hello/version
  elif ! cmp -s "$state/hello" /srv/hello/hello || ! cmp -s "$state/version" /srv/hello/version; then
    systemctl stop hello
    cp -p "$state/hello" "$state/version" /srv/hello/ && systemctl start hello
  fi
}

# devlab_gitlab_push <name> [branch]: commits what changed in the check's clone and pushes it. Prints
# the commit.
devlab_gitlab_push() {
  local repo=$DEVLAB_CHECK_DIR/hello
  devlab_hello_commit "$repo" "devlab check: $1" || return 1
  git -C "$repo" rev-parse HEAD >>"$DEVLAB_GITLAB_CHECK/commits"
  devlab_gitlab_git "$repo" push -q origin "HEAD:refs/heads/${2:-main}" 2>/dev/null || return 1
  git -C "$repo" rev-parse HEAD
}

# devlab_gitlab_jobs <commit> <seconds> [source]: waits until no job of the commit's newest pipeline
# is left that can run by itself, and prints its jobs as a JSON list of {id, name, stage, status,
# files}, in the order of the stages; [] if no pipeline starts within 20 seconds. Source: push,
# merge_request_event, ...
devlab_gitlab_jobs() {
  local begin=$SECONDS deadline=$((SECONDS + $2)) pipeline jobs='[]'
  while [ "$SECONDS" -lt "$deadline" ]; do
    pipeline=$(devlab_gitlab_project GET "/pipelines?sha=$1${3:+&source=$3}" 2>/dev/null |
      jq 'map(select(.status != "skipped"))[0].id // empty')
    if [ -n "$pipeline" ]; then
      jobs=$(devlab_gitlab_project GET "/pipelines/$pipeline/jobs?per_page=100" 2>/dev/null |
        jq -c '[sort_by(.id)[] | {id, name, stage, status, files: (.artifacts_file.filename != null)}]')
      if jq -e 'length > 0 and all(.[]; .status | IN("success", "failed", "manual", "skipped", "canceled"))' \
        <<<"${jobs:-[]}" >/dev/null; then
        # GitLab starts the next stage a moment after the last job of a stage has ended.
        sleep 1
        if devlab_gitlab_project GET "/pipelines/$pipeline" 2>/dev/null |
          jq -e '.status | IN("success", "failed", "manual", "skipped", "canceled")' >/dev/null; then break; fi
      fi
    elif [ $((SECONDS - begin)) -ge 20 ]; then
      break
    fi
    sleep 1
  done
  printf '%s\n' "${jobs:-[]}"
}

# devlab_gitlab_artifact <job id>: the SHA-256 of the file `hello` in the job's artifacts, or nothing.
devlab_gitlab_artifact() {
  local file=$DEVLAB_CHECK_DIR/artifact
  if devlab_gitlab_project GET "/jobs/$1/artifacts/hello" >"$file" 2>/dev/null; then
    sha256sum "$file" | cut -d' ' -f1
  fi
  rm -f "$file"
}

# devlab_gitlab_live: "<version> <SHA-256 of the program>" of production, or nothing.
devlab_gitlab_live() {
  local answer
  answer=$(curl -fs -m 3 http://gitlab:8090/ | sed -nE 's/.* hello ([^ ]+) on .*/\1/p')
  [ -n "$answer" ] && printf '%s %s\n' "$answer" "$(sha256sum /srv/hello/hello | cut -d' ' -f1)"
}
