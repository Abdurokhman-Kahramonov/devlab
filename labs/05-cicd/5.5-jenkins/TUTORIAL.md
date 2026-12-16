Jenkins is older than every other tool in this module, and it runs in thousands of companies. It looks
different, but the ideas are the ones you know: a file in the repository says what to do, a machine
does it, and an exit code decides. The practice uses a job and a repository of its own, `practice`, so
the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## The same things, other names

| GitHub and Gitea Actions | Jenkins |
|---|---|
| `.github/workflows/ci.yml` | `Jenkinsfile` |
| Workflow run | Build, numbered `#1`, `#2`, … |
| Job with `needs:` | `stage`; stages run one after another |
| `run: go test ./...` | `sh 'go test ./...'` |
| Runner | Agent |
| Secret | Credentials |
| `github.sha` | `GIT_COMMIT` |
| Approval, `workflow_dispatch` | `input` |

## A first Jenkinsfile

```run
cd ~/practice && cat Jenkinsfile
```

`agent any` means "on any machine that is free". Here that is always the Jenkins server itself, to save
memory. Don't copy that: a Jenkinsfile that runs on the server can read every password Jenkins
keeps, as a runner's user with too many rights could in lab 5.3. Real Jenkins servers run no builds
themselves and send them to other machines, the agents. `stages` holds the stages, each stage has `steps`, and
`sh` runs a shell command. If a command ends with an error, the build stops there.

A mistake in this file costs a push each time. So let Jenkins read it first. Jenkins brings its own
command line program:

```run
curl -s -o ~/jenkins-cli.jar http://ci:8080/jnlpJars/jenkins-cli.jar
```

```run
java -jar ~/jenkins-cli.jar -s http://ci:8080 -auth learner:learner-devlab declarative-linter < Jenkinsfile
```

```quiz
What is a `Jenkinsfile`?
- [x] The pipeline as a file in the repository
- [ ] The settings of the Jenkins server
- [ ] A list of users
```

## A job and a build

Put the file into a repository:

```run
git init -q && git add Jenkinsfile && git commit -qm "First pipeline" && git push -q http://ci:3000/learner/practice main
```

A **job** tells Jenkins where the repository is. On the web page that is **New Item** → **Pipeline** →
**Pipeline script from SCM**. Here the settings are ready in a file:

```run
java -jar ~/jenkins-cli.jar -s http://ci:8080 -auth learner:learner-devlab create-job practice < job.xml
```

Now a build, and we watch its output. It is the same as **Build Now** and **Console Output**:

```run
java -jar ~/jenkins-cli.jar -s http://ci:8080 -auth learner:learner-devlab build practice -s -v
```

Read it from the top: Jenkins clones the repository, then each `[Pipeline]` line is a step. At the end
stands `Finished: SUCCESS`.

> In a real company nobody presses *Build Now*. The Git server calls Jenkins after each push (a
> *webhook*). Here you press it yourself, so that you see each step.

## Two kinds of quotes

This one costs beginners hours:

| In the Jenkinsfile | Who fills in the variable |
|---|---|
| `sh 'echo $GIT_COMMIT'` | The **shell**, from the environment |
| `sh "echo ${env.GIT_COMMIT}"` | **Jenkins**, before the shell starts |

Use **single** quotes unless you have a reason not to. With a secret it matters even more: in double
quotes Jenkins writes the secret into the command itself, where other programs on the machine can
read it.

```quiz
Which line is right for a secret in the variable `TOKEN`?
- [x] `sh 'echo "$TOKEN" | docker login ci:3000 -u learner --password-stdin'`
- [ ] `sh "docker login ci:3000 -u learner -p ${TOKEN}"`
- [ ] `sh 'docker login ci:3000 -u learner -p abc123'`
```

## Credentials

Jenkins keeps secrets under **Manage Jenkins** → **Credentials**, each with an ID. A stage borrows them
for a few steps:

```groovy
withCredentials([usernamePassword(credentialsId: 'registry',
    usernameVariable: 'LOGIN', passwordVariable: 'TOKEN')]) {
  sh 'echo "$TOKEN" | docker login ci:3000 -u "$LOGIN" --password-stdin'
}
```

Inside the braces `LOGIN` and `TOKEN` exist; after them they're gone. In the log the token is `****`.

## Ask a person

A stage with `input` waits until somebody answers on the web page:

```run
sed -i "s/^  stages {/  stages {\n    stage('Ask') {\n      input { message 'Go on?' }\n      steps { echo 'Somebody said yes' }\n    }/" Jenkinsfile && cat Jenkinsfile
```

```run
git commit -qam "Ask first" && git push -q http://ci:3000/learner/practice main
```

```run
java -jar ~/jenkins-cli.jar -s http://ci:8080 -auth learner:learner-devlab build practice -w
```

```run
sleep 8; java -jar ~/jenkins-cli.jar -s http://ci:8080 -auth learner:learner-devlab console practice 2 | tail -n 5
```

It stands still at *Proceed or Abort*. Open `http://<address of the VM ci>:8080`, log in, go to
`practice` → `#2` → **Console Output** and press **Proceed**. Or stop it here:

```run
java -jar ~/jenkins-cli.jar -s http://ci:8080 -auth learner:learner-devlab stop-builds practice
```

```quiz
A stage has `input`. When do its `steps` run?
- [x] After a person said yes
- [ ] At once; the question comes at the end
- [ ] Only at night
```

## The same elsewhere

GitLab asks with `when: manual`, GitHub with a protected *environment*. The sentence behind it is
always the same: **everything before the question is automatic, and what goes out afterwards is exactly
what was tested.** So the stage after the question never builds again. It gives the tested image a
second name.

## Clean up

```run
java -jar ~/jenkins-cli.jar -s http://ci:8080 -auth learner:learner-devlab delete-job practice
```

```run
curl -s -X DELETE -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice; cd ~ && rm -rf ~/practice ~/jenkins-cli.jar
```

Now switch to **Practice**, and bring the real pipeline to Jenkins.
