# Test every change automatically

Acme Tea Co. keeps its greeting app in the Git repository **`acme/hello`**. It has good tests, but
nobody runs them. Right now a colleague, Nodira, has a pull request open that looks harmless and
would take the app out of the load balancer.

Give the repository a **pipeline** that tests every change, and make the server refuse changes whose
tests fail.

The Git server is **Gitea**, on this VM. Its pipelines use the same files as **GitHub Actions**.

| | |
|---|---|
| Web page | `http://<address of the VM ci>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/hello`; your clone is in `~/hello`, and `git push` works without a password |
| Runner | one, with the label `ubuntu-latest`; it has Go, Docker and the action `actions/checkout@v7` |

The address is in the line above the terminal; `hostname -I` prints it too (the first one).

## Your task
1. Write the workflow **`.github/workflows/ci.yml`** on `main`. It runs
   - for every **pull request**, and for every **push to `main`**;
   - on `ubuntu-latest`: check out the code, then `go vet ./...`, `go test ./...` and
     `go build -o hello .`
2. **Protect the branch `main`** (Settings → Branches of the repository): nobody pushes to it
   directly any more, and a pull request can only be merged when the status check of your workflow is
   green.
3. Nodira's **pull request 1** (branch `friendly-greeting`) has the new greeting everybody wants, and
   one bug. Bring your workflow into that branch, let the pipeline find the bug, fix it **in that
   branch**, and **merge** the pull request. Don't change the tests.

## Done when
- The newest run on `main` is green.
- A pull request with a failing test gets a red status and the server refuses to merge it; a good
  one gets a green status. (The check opens two pull requests of its own and removes them again.)
- Nobody can push directly to `main`.
- Pull request 1 is merged: `main` has the new greeting, and `/health` still answers as before.

## Commands you'll use
`git switch`, `git pull`, `git merge`, `git commit`, `git push`, `nano`, `go vet`, `go test`,
`go build`.
