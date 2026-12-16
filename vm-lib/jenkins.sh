#!/usr/bin/env bash
# devlab helpers for lab 5.5, installed at /opt/devlab/lib/jenkins.sh: Jenkins LTS as a service on
# the `ci` VM. cloud-init downloads it (devlab_jenkins_install); it only runs while 5.5 needs it.
# The program and every plugin are checked against a pinned SHA-256 (D49). Every step returns on
# failure by itself.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/hello-repo.sh"

# Pinned versions (2026-12-16). Bump by PR.
DEVLAB_JENKINS_VERSION=2.580.3
DEVLAB_JENKINS_SHA256=39f69dbd41d78b050183684f81e2eb581bf032ed1c529e5d8fa8884b5fd062e2
# "<plugin> <version> <sha256>": workflow-job, workflow-cps, workflow-basic-steps, workflow-durable-task-step,
# pipeline-model-definition, pipeline-input-step, git, credentials-binding, pipeline-graph-view
# and everything they need, as listed for this Jenkins version in
# https://updates.jenkins.io/dynamic-stable-$DEVLAB_JENKINS_VERSION/update-center.actual.json
DEVLAB_JENKINS_PLUGINS=(
  "apache-httpcomponents-client-4-api 4.5.14-269.vfa_2321039a_83 cea2f61cc72890b962fd4b767c31778c6cb30015b4a8758b4c26b62e51ca9533"
  "asm-api 9.11.1-226.vff833a_e4c58e ba315fe727be0311cd5115205a09a2abb550b73287cc4ee07af5f7ef6502f1f8"
  "bouncycastle-api 2.30.1.87-312.v7904f076cdfd 4ba9529593320670caa925ce3a0cc826f88c4c026ca82741193071a3786ed648"
  "branch-api 2.1303.v9f3b_95dc329d 6ecfc3d335cec791008a2d06ca933c6ccc97db1c14a4aee5030affebb97482e0"
  "caffeine-api 3.3.1-214.v18eb_56b_34920 768ed05774f12d85bf8ecff5d509f037810d1359de8b4fb1385624f6f547c90b"
  "cloudbees-folder 6.1107.v31f8955765c8 e420a2a6f15e8b2e16d38c79a4f2fdeca70cec2dff835e8ea337f3085b723f48"
  "commons-lang3-api 3.21.0-122.v6a_ea_4fd34049 4d6194f8d3b3f2b69264f0403fe5a51846236a41f4e363f6aae45f82f7761657"
  "commons-text-api 1.15.0-218.va_61573470393 ae2abdf957694f4aa39b9ba0b539edabc384f3da277551879e34ffb22fb13764"
  "credentials 1525.va_cb_e1fa_4cc2a_ 0c9ff1e3a4b9d8ce40dc19787b9087c3138c753f9267aa33934ea201d3aae85b"
  "credentials-binding 728.v902a_273b_8947 bd7d1a187e35c8e2b6619cd50f2f8c5d28aafc4ef8fd9de572fb2cfa464f466d"
  "display-url-api 2.226.vff1391f4a_9c4 e9ebff6cb8ac7aee3df4c4c5d479cbaf7737fd28b791b9d0834458b055860eb8"
  "durable-task 693.v48cb_3a_dd448a_ c45425cda81208797118988245f07d264f81a4229daefbabe3781ee2e481a7d4"
  "git 5.11.1 b9d7d72d967bbf35d6d5122de71bb6c030c01560cd3d72d0bff310ad1c6df40d"
  "git-client 6.7.3 156585bb9d5a663c3588fb6d074e9e26b85d993ded6794b16d03e510e821c622"
  "gson-api 2.15.0-212.v085f60a_8093b_ db390356191cd010beccf9f775c78b206b5a5d132d5c2ceda6a49dfab82dd631"
  "instance-identity 203.v15e81a_1b_7a_38 df2b3205a6177248f12b294650a60405f65ba2cd503ca9599b2dcb72c1de5018"
  "ionicons-api 113.ve4e1b_0b_09616 9699192d2e464a44e01523b8ea498e4f41efdeacdbbbe00cbe8b400289aaa75d"
  "jackson-annotations2-api 2.23-28.v3db_d0f5f2387 791cf6f53addb5a11b4fc50e977de7d38657956b3d076a82b3000eae67c2b32c"
  "jackson2-api 2.22.4-449.v4ee9f4ec4123 3333380ef2117532473792dbdd1c206d68e8a2c1b534c5a5a48d1fa5920503ae"
  "jackson3-api 3.3.1-111.v6000059532de 7c4304b124ffe39079dfcc62c2df8334c6bb6c82d74a609864d716abf64e1bdc"
  "jakarta-activation-api 2.1.4-1 e62298341742f14b374045387ba641ad8a19376793c76bdafebb4a05b5099712"
  "jakarta-mail-api 2.1.5-1 244735ea85a51332c079d235a5713e70d3810bea62332894002acc39914ce11b"
  "jakarta-xml-bind-api 4.0.9-19.v2b_a_5b_44d9a_1c 2f59227936687ec00f7ea62b550e7a6e9c86cda3423f3567ffe66bbdf235ffb5"
  "javax-activation-api 1.2.0-8 e96e88c52edf07ba00fb45b26cc411a7a95fa3d4491aaa1a5d36637665880560"
  "jaxb 2.3.9-143.v5979df3304e6 38ddf4cf5db61a591044130c2f7ccb2b7aa9abebc8fcd8a6953f8da550d002ed"
  "joda-time-api 2.15.2-217.veb_c26565f52f bb645e4eb03e4f673fde9cbde10cc48c03677e3569a00b681c0355686fc8dd3d"
  "json-api 20261213-235.v45ea_a_9ef118b_ cc535174be6dc22f77fba35ce57c5b921557193d4524de9051857f0de7230d28"
  "mailer 534.v1b_36f5864073 5426a66a3f879d25fcb4baff678a28422afbabff22cd6e4f0f998fc67a3dc3fa"
  "mina-sshd-api-common 2.20.1-199.v8ce76b_c93542 d9db07feb1f05b46f2595cef06d3167f9c63b5e43f2a672c61e98b2817291606"
  "mina-sshd-api-core 2.20.1-199.v8ce76b_c93542 b47c79efc0d435716a6df6c5e1bdefe73e3d8ee8ea884842e203ee36ac41f532"
  "pipeline-build-step 609.v509153b_3e9ed 76238d18c82c18eed83696f9bc4f36241280cc16ba0f6d5ae962ca428a5ca864"
  "pipeline-graph-view 1053.v9df19e6ceed2 4a92651101fb02e0db24170211ef1b4cc14b7d3c20df51a2fa61807f75bff8ff"
  "pipeline-groovy-lib 822.vc95f70dea_db_7 a633824da17e95fe2a9f03e8d951a771c70a729e987fc51874146723f3b6343b"
  "pipeline-input-step 569.v0f8e151653c2 3626221b9772e10aa243bce7274b28b95669d3fb519d5dfdd1657f9243e3ce0e"
  "pipeline-model-api 2.2296.vdf475b_647b_d8 5b8f945608718424af418e8b2248a87d040f09f9569cf1af764027d781c2fd4b"
  "pipeline-model-definition 2.2296.vdf475b_647b_d8 141e9a9b3b9f6601703997212a080fbbcc425612f668ca5cd3fe1efa5a10fd6e"
  "pipeline-model-extensions 2.2296.vdf475b_647b_d8 0ce0d5299c99f7b6ddc3d65580772d89acbc746ba360cb3848d52597f273382d"
  "pipeline-stage-step 345.va_96187909426 2eba433b28f2dfc90519e233b14264890f97b93b78e25c664d56607141fcd94b"
  "pipeline-stage-tags-metadata 2.2296.vdf475b_647b_d8 95e4e435a5556920495e26907bcae753f30136d7b31ac8ce1d6b0c5b40e3a559"
  "plain-credentials 199.v9f8e1f741799 b5e5e35cf93ad3b818a983916cbcdf3f7866699410a4df923e6a2968ecc3a448"
  "scm-api 732.v830c71a_cfed3 9d254c19aa0c1087213ad3460e66ad273600cd6be5e336a9c22ad4c441bfba39"
  "script-security 1436.1438.v3dc5ef7d16f2 16f837642f2b07f4d96c5d008d3c7bb4141bbc7a9b942e306f14dcca2eea1233"
  "snakeyaml-api 2.7-152.vc672728cf536 bfa595a283634c8dd63aa8d1b039cf3d3f52e0952048058fc0b9a4826ca06508"
  "snakeyaml-engine-api 3.2-18.v885ed7ff698f 89c14c0ac2816c1efc192dd333b4b26d97ae58d2ab1d492e8b52feca406e220e"
  "ssh-credentials 372.va_250881b_08cd 7b4d035b05b331038f3dfa99ddfef0cabbacede8f0ad2a6ca9611fb0844108a9"
  "structs 362.va_b_695ef4fdf9 a0a5db44f2cb082a9ec6572c088340521f033fff8c351fc7eba9ef7f07dbbf8d"
  "variant 70.va_d9f17f859e0 12e214ea694469a4461b55881ecb4074ae5dfb04797dbc0dad390f6f4bc75aaf"
  "woodstox-core-api 7.3.0-16.v017f30ed004c fca0ce7cd19274833df226cd6746d71ce4025b784a81bd5b8512730f5d34a9df"
  "workflow-api 1429.v7a_1b_efb_a_f7c5 79001c37c117dc29cd2de2b19684d19e6fe77aa5439b609ba2111de5a81df9fb"
  "workflow-basic-steps 1129.v60e3c7e6654d 2bf01de85b659efe382560237e3c49760cb6e539074e6af31afcd5e7c2787527"
  "workflow-cps 4407.v05c0cb_8fb_827 a2d3ee32c8b63dde99bb12e3a9298bc11cfe740ba2ca524f75e50e44f87670ac"
  "workflow-durable-task-step 1479.v56e587f413a_7 a0f0f1464ce3592f76d0f0079ce9fc2d4272594f995bf3d1a7ede4cd5031452e"
  "workflow-job 1624.ve973eb_34e031 7fbdbbe2088d80fb1fd7807332179e879a1c4e85ff08a7e7b945ba9d4470fbb0"
  "workflow-multibranch 842.v3a_b_59b_57b_e6e af26afd93b5d730d203d8f58d1e104712ad1a7ddcf6837886d3272b1c0057e46"
  "workflow-scm-step 487.v41313a_96b_65d 532fc247cba83845df3c7fccaabfc3cb1f637729b145211728bcb974a3a67552"
  "workflow-step-api 730.vdc9cb_b_1ea_43a_ f6f05d656fc88fbf89bef20a0fc981da6f5cbde2c486bb8589bb2c951ca78fdf"
  "workflow-support 1035.v6a_23b_e298a_5d 9e284f3cc1e97a83996a7db1c2640044581ba2542ae1453f4a5bcfbd7b940a37"
)
DEVLAB_JENKINS_DIR=/opt/jenkins
DEVLAB_JENKINS_HOME=/var/lib/jenkins
DEVLAB_JENKINS_STATE=/var/lib/devlab/jenkins
DEVLAB_JENKINS_URL=http://ci:8080
# Where Jenkins itself listens, behind devlab_guard (gitea.sh).
DEVLAB_JENKINS_BEHIND=18088

# devlab_jenkins_install: Java, Jenkins and its plugins, and the service, not started.
devlab_jenkins_install() {
  local entry name version sha list
  devlab_apt_install openjdk-21-jre-headless || return 1
  install -d -m 755 "$DEVLAB_JENKINS_DIR/plugins" || return 1
  devlab_k8s_fetch "https://get.jenkins.io/war-stable/$DEVLAB_JENKINS_VERSION/jenkins.war" \
    "$DEVLAB_JENKINS_SHA256" "$DEVLAB_JENKINS_DIR/jenkins.war" || return 1
  # All at once (one by one takes minutes), then every file against its checksum.
  list=$(mktemp -d) || return 1
  for entry in "${DEVLAB_JENKINS_PLUGINS[@]}"; do
    read -r name version sha <<<"$entry"
    printf 'url = "https://updates.jenkins.io/download/plugins/%s/%s/%s.hpi"\noutput = "%s.jpi"\n' \
      "$name" "$version" "$name" "$name" >>"$list/urls"
    printf '%s  %s.jpi\n' "$sha" "$name" >>"$list/sums"
  done
  echo "Downloading ${#DEVLAB_JENKINS_PLUGINS[@]} Jenkins plugins..."
  curl -fsSL --proto '=https' --proto-redir '=https' --parallel --parallel-max 8 --retry 5 \
    --connect-timeout 20 --speed-limit 1000 --speed-time 60 --max-time 900 \
    --output-dir "$DEVLAB_JENKINS_DIR/plugins" -K "$list/urls" || return 1
  if ! (cd "$DEVLAB_JENKINS_DIR/plugins" && sha256sum -c --quiet "$list/sums"); then
    rm -rf "$DEVLAB_JENKINS_DIR/plugins" "$list"
    echo "devlab: a Jenkins plugin does not match its pinned SHA-256; refusing it" >&2
    return 1
  fi
  rm -rf "$list"
  id jenkins &>/dev/null ||
    useradd --system --home-dir "$DEVLAB_JENKINS_HOME" --shell /bin/bash jenkins || return 1
  usermod -aG docker jenkins || return 1
  cat >/etc/systemd/system/jenkins.service <<UNIT || return 1
[Unit]
Description=Jenkins
After=network.target gitea.service docker.service

[Service]
User=jenkins
WorkingDirectory=$DEVLAB_JENKINS_HOME
Environment=HOME=$DEVLAB_JENKINS_HOME JENKINS_HOME=$DEVLAB_JENKINS_HOME GOTOOLCHAIN=local
ExecStart=/usr/bin/java -Xmx512m -Djenkins.install.runSetupWizard=false -Djenkins.model.Jenkins.slaveAgentPort=-1 -jar $DEVLAB_JENKINS_DIR/jenkins.war --httpListenAddress=127.0.0.1 --httpPort=$DEVLAB_JENKINS_BEHIND
SuccessExitStatus=143
Restart=on-failure

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
}

# devlab_jenkins_guard: the guard for Jenkins, also in VMs created by devlab 0.5.0, where Jenkins
# itself listens on port 8080 and opens another port for agents. Call it while Jenkins is stopped.
devlab_jenkins_guard() {
  local unit=/etc/systemd/system/jenkins.service
  sed -i 's/=false -jar/=false -Djenkins.model.Jenkins.slaveAgentPort=-1 -jar/' "$unit" || return 1
  systemctl daemon-reload || return 1
  devlab_guard jenkins 8080 "$DEVLAB_JENKINS_BEHIND" || return 1
  sed -i "s/ --httpPort=8080\$/ --httpListenAddress=127.0.0.1 --httpPort=$DEVLAB_JENKINS_BEHIND/" "$unit" || return 1
  systemctl daemon-reload
}

# devlab_jenkins_stop: for the other labs: not running, and not at boot.
devlab_jenkins_stop() { systemctl disable --now jenkins >/dev/null 2>&1 || true; }

# devlab_jenkins_start <registry token>: a fresh Jenkins with the users learner and devlab (for
# checks), the credentials `registry`, and the pipeline job `hello` that reads Jenkinsfile from
# main of acme/hello.
devlab_jenkins_start() {
  local api
  devlab_jenkins_stop
  devlab_jenkins_guard || true # devlab_guard_test tells
  rm -rf "$DEVLAB_JENKINS_HOME" || return 1
  install -d -o jenkins -g jenkins -m 750 "$DEVLAB_JENKINS_HOME" "$DEVLAB_JENKINS_HOME/plugins" \
    "$DEVLAB_JENKINS_HOME/init.groovy.d" || return 1
  install -o jenkins -g jenkins -m 644 -t "$DEVLAB_JENKINS_HOME/plugins" "$DEVLAB_JENKINS_DIR"/plugins/*.jpi || return 1
  install -d -m 700 "$DEVLAB_JENKINS_STATE" || return 1
  # Jenkins wants a version nibble (11) and 32 hex digits.
  api=11$(openssl rand -hex 16) || return 1
  (umask 077 && printf '%s' "$api" >"$DEVLAB_JENKINS_STATE/token" &&
    printf '%s' "$1" >"$DEVLAB_JENKINS_STATE/registry-token") || return 1
  # From files, so that the tokens aren't visible in the process list.
  (umask 077 && jq -n --rawfile api "$DEVLAB_JENKINS_STATE/token" \
    --rawfile registry "$DEVLAB_JENKINS_STATE/registry-token" --arg password "$DEVLAB_GITEA_LEARNER_PASSWORD" \
    '{api: $api, registry: $registry, password: $password}' >"$DEVLAB_JENKINS_HOME/devlab.json") || return 1
  rm -f "$DEVLAB_JENKINS_STATE/registry-token"
  cat >"$DEVLAB_JENKINS_HOME/init.groovy.d/devlab.groovy" <<'GROOVY' || return 1
import com.cloudbees.plugins.credentials.CredentialsScope
import com.cloudbees.plugins.credentials.SystemCredentialsProvider
import com.cloudbees.plugins.credentials.impl.UsernamePasswordCredentialsImpl
import hudson.plugins.git.GitSCM
import hudson.security.FullControlOnceLoggedInAuthorizationStrategy
import hudson.security.HudsonPrivateSecurityRealm
import jenkins.model.Jenkins
import jenkins.model.JenkinsLocationConfiguration
import jenkins.security.ApiTokenProperty
import org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition
import org.jenkinsci.plugins.workflow.job.WorkflowJob

def file = new File(Jenkins.get().rootDir, 'devlab.json')
if (!file.exists()) { return }
def secrets = new groovy.json.JsonSlurperClassic().parse(file)
file.delete()
def jenkins = Jenkins.get()
def realm = new HudsonPrivateSecurityRealm(false, false, null)
realm.createAccount('learner', secrets.password)
def devlab = realm.createAccount('devlab', UUID.randomUUID().toString())
def tokens = devlab.getProperty(ApiTokenProperty)
tokens.tokenStore.addFixedNewToken('checks', secrets.api, java.time.LocalDate.now().plusYears(5))
devlab.save()
jenkins.securityRealm = realm
def strategy = new FullControlOnceLoggedInAuthorizationStrategy()
strategy.allowAnonymousRead = false
jenkins.authorizationStrategy = strategy
// A build that waits for an answer keeps its executor (agent any), so a few more than needed.
jenkins.numExecutors = 4
jenkins.save()
// Its command line program asks for this address.
JenkinsLocationConfiguration.get().url = 'http://ci:8080/'
def store = SystemCredentialsProvider.instance
store.credentials.add(new UsernamePasswordCredentialsImpl(CredentialsScope.GLOBAL, 'registry',
    'Registry ci:3000', 'learner', secrets.registry))
store.save()
def job = jenkins.createProject(WorkflowJob, 'hello')
def scm = new GitSCM(GitSCM.createRepoList('http://ci:3000/acme/hello', null),
    [new hudson.plugins.git.BranchSpec('*/main')], null, null, [])
job.definition = new CpsScmFlowDefinition(scm, 'Jenkinsfile')
job.description = 'Tests, builds and releases acme/hello as its Jenkinsfile says.'
job.save()
GROOVY
  chown -R jenkins:jenkins "$DEVLAB_JENKINS_HOME" || return 1
  systemctl enable --now jenkins >/dev/null 2>&1 || return 1
  # Without its setup script Jenkins would be open to everybody.
  devlab_jenkins_wait 180 || { devlab_jenkins_stop; return 1; }
  devlab_guard_test "$DEVLAB_JENKINS_URL/login" || true
}

# devlab_jenkins_wait <seconds>: until Jenkins is up and the job exists.
devlab_jenkins_wait() {
  local deadline=$((SECONDS + $1))
  until devlab_jenkins_api /job/hello/api/json >/dev/null 2>&1; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "devlab: Jenkins doesn't answer:" >&2
      journalctl -u jenkins -u devlab-guard@jenkins -n 30 --no-pager >&2
      return 1
    fi
    sleep 2
  done
}

# devlab_jenkins_api <path> [curl options...]: Jenkins as the user devlab.
devlab_jenkins_api() {
  local path=$1
  shift
  curl -fsS -g -m 30 "$@" \
    -K <(printf 'user = "devlab:%s"\n' "$(cat "$DEVLAB_JENKINS_STATE/token")") "$DEVLAB_JENKINS_URL$path"
}

# devlab_jenkins_groovy <script>: runs it inside Jenkins and prints its output (the script console).
devlab_jenkins_groovy() { devlab_jenkins_api /scriptText --data-urlencode "script=$1"; }

# devlab_jenkins_build <seconds>: starts the job and waits until it ends or asks a person. Prints
# "<number> <SUCCESS|FAILURE|...|WAITING|RUNNING|NONE>".
devlab_jenkins_build() {
  local number deadline=$((SECONDS + $1)) state=NONE
  number=$(devlab_jenkins_api '/job/hello/api/json?tree=nextBuildNumber' | jq .nextBuildNumber) || return 1
  devlab_jenkins_api '/job/hello/build?delay=0sec' -X POST >/dev/null 2>&1
  while [ "$SECONDS" -lt "$deadline" ]; do
    state=$(devlab_jenkins_state "$number")
    case "$state" in NONE | RUNNING) sleep 1 ;; *) break ;; esac
  done
  printf '%s %s\n' "$number" "$state"
}

# devlab_jenkins_state <number>
devlab_jenkins_state() {
  devlab_jenkins_groovy "
    def run = jenkins.model.Jenkins.get().getItem('hello').getBuildByNumber($1)
    def ask = run?.getAction(org.jenkinsci.plugins.workflow.support.steps.input.InputAction)
    print(run == null ? 'NONE' : !run.building ? run.result : ask != null && ask.executions ? 'WAITING' : 'RUNNING')" \
    2>/dev/null || printf NONE
}

# devlab_jenkins_answer <number> <proceed|abort> <seconds>: answers the question of a build and
# prints how the build ended.
devlab_jenkins_answer() {
  local deadline=$((SECONDS + $3)) state action=doProceedEmpty
  if [ "$2" = abort ]; then action=doAbort; fi
  devlab_jenkins_groovy "
    def run = jenkins.model.Jenkins.get().getItem('hello').getBuildByNumber($1)
    run.getAction(org.jenkinsci.plugins.workflow.support.steps.input.InputAction).executions.each { it.$action() }" \
    >/dev/null 2>&1
  while :; do
    state=$(devlab_jenkins_state "$1")
    if [ "$state" != RUNNING ] && [ "$state" != WAITING ] || [ "$SECONDS" -ge "$deadline" ]; then break; fi
    sleep 1
  done
  printf '%s\n' "$state"
}

# devlab_jenkins_delete_from <number>: removes the check's own builds, from this one on. After an
# interrupted check, newer builds may be the learner's, so the commit decides. A build has to end
# before it is deleted, or it keeps its executor for good.
devlab_jenkins_delete_from() {
  local commits=all
  if [ -z "$DEVLAB_CHECK_OWN" ]; then
    commits=$(grep -xE '[0-9a-f]{40}' "$DEVLAB_CHECK_STATE/commits" 2>/dev/null | paste -sd " " -)
  fi
  devlab_jenkins_groovy "
    def job = jenkins.model.Jenkins.get().getItem('hello')
    def queue = jenkins.model.Jenkins.get().queue
    queue.getItems(job).each { queue.cancel(it) }
    def commits = '$commits'.split(' ') as List
    def commit = { it.getAction(hudson.plugins.git.util.BuildData)?.lastBuiltRevision?.sha1String }
    def builds = job.builds.findAll { it.number >= $1 && (commits == ['all'] || commit(it) in commits) }
    for (int i = 0; i < 100 && builds.any { it.building }; i++) {
      // Politely first; a build that is only just starting doesn't listen yet, so ask again.
      builds.findAll { it.building }.each { if (i < 25) { it.doStop() } else if (i % 10 == 0) { it.doKill() } }
      sleep(200)
    }
    builds.each { it.delete() }
    job.updateNextBuildNumber($1)" >/dev/null 2>&1
}

# devlab_jenkins_check_trap: like devlab_hello_check_trap, and it also removes the builds of the
# check and puts the tag `released` back. Works after an interrupted check too.
devlab_jenkins_check_trap() { devlab_hello_check_trap devlab_jenkins_check_cleanup; }

# devlab_jenkins_check_begin: remembers what devlab_jenkins_check_cleanup goes back to.
devlab_jenkins_check_begin() {
  # The whole manifest: the registry forgets it when the tag moves and nothing else names it.
  devlab_hello_manifest GET released >"$DEVLAB_JENKINS_STATE/released" 2>/dev/null || true
  devlab_jenkins_api '/job/hello/api/json?tree=nextBuildNumber' | jq .nextBuildNumber \
    >"$DEVLAB_JENKINS_STATE/first-build"
}

devlab_jenkins_check_cleanup() {
  local first=$DEVLAB_JENKINS_STATE/first-build released=$DEVLAB_JENKINS_STATE/released
  if [ -s "$first" ]; then
    devlab_jenkins_delete_from "$(cat "$first")"
    if [ -s "$released" ]; then devlab_hello_tag_back released "$released"; fi
    rm -f "$first" "$released"
  fi
  devlab_hello_check_cleanup
}
