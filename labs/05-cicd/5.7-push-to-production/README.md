# Boss: the pipeline nobody trusts

The greeting app of Acme Tea Co. has a pipeline that is supposed to do everything: a `git push` to
`main` is tested, built, and live in production a few minutes later. The person who wrote it left.
Since then people say things like:

> "I pushed a fix on Monday. The page still shows the old version."
> "The last release broke the health check. Didn't we have a test for that?"
> "Somebody in IT cleaned up old access tokens on Friday. That can't have anything to do with it."

Make it a pipeline people can trust again: **a push is live in under five minutes, and a change whose
tests fail never gets there.**

| | |
|---|---|
| Web page | `http://<address of the VM ci>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/hello`, clone in `~/hello`; the pipeline is `.github/workflows/deploy.yml` |
| Registry | `ci:3000/acme/hello:<commit>`; secret `REGISTRY_TOKEN` |
| Production | namespace `production`, Deployment `hello`, `http://production/` inside the VM |
| Secret `KUBECONFIG` | a `kubectl` login for the namespace `production`; it works |
| Runner | `gitea-runner.service` on this VM |

`main` isn't protected, and has to stay so in this lab: the check pushes commits of its own.

There are **four** faults, each of a different kind. Some hide behind others: after a repair, push and
look again.

## Your task
1. Find and repair the four faults. Repair the pipeline you have; don't deploy by hand.
2. `main` has to be healthy too: what is live answers `GET /health` with `{"status":"UP"}`.
3. Write down for each fault what you saw, what the cause was and how you fixed it, in
   `~/answers/notes.md`.

## Done when
- The newest commit on `main` is live at `http://production/`, and the app is healthy.
- A commit that the check pushes to `main` is live within five minutes, without anybody's help.
- A commit with a failing test makes the run red, and production stays as it was.
- The image in production comes from the registry and is named after its commit.
- The notes aren't checked, but the check reminds you if they're missing.

## Commands you'll use
The web page (Actions, and the repository's Settings), `git`, `go test`, `journalctl -u`,
`systemctl`, `kubectl get`, `kubectl describe`, `curl`.
