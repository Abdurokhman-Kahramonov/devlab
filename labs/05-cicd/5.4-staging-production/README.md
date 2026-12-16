# Staging first, production on your word

Every commit on `main` of `acme/hello` is tested and becomes an image. Getting it to the servers is
still done by hand, and last week somebody typed the wrong version into the wrong window.

Build the rest of the road: every commit goes to **staging** by itself, and the version that was
tried there goes to **production** when a person says so. The same image, not a new build.

| | |
|---|---|
| Web page | `http://<address of the VM ci>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/hello`, clone in `~/hello`; its workflow tests, builds and pushes `ci:3000/acme/hello:<commit>` |
| Staging | namespace `staging`, `http://staging/` inside the VM |
| Production | namespace `production`, `http://production/` inside the VM |
| In both | a Deployment `hello` with one container, also called `hello` |
| Secret `KUBECONFIG` | already in the repository: a `kubectl` login that may only change these two namespaces |

`kubectl`, `docker` and `curl` are installed where the jobs run. `main` isn't protected.

## Your task
1. Add a job **`staging`** to `.github/workflows/ci.yml`. After the image was pushed, and only on
   `main`, it puts the image of this commit into the Deployment in `staging`, waits for the rollout,
   and then asks `http://staging/` whether the new version really answers.
2. Write a second workflow, **`.github/workflows/promote.yml`**, that a person starts by hand
   (`workflow_dispatch`) with the input **`version`**, a commit. It puts
   `ci:3000/acme/hello:<version>` into the Deployment in `production` and waits for the rollout.
3. If there is **no image** for this version, `promote.yml` must fail **before** it changes anything
   in production.
4. Use it: bring the newest commit to production.

## Done when
- Staging and production run the image of the newest commit on `main`.
- A new commit is on staging without anybody's help, while production stays as it was.
- After `promote.yml` was started with that commit, production runs the same image as staging.
- Started with a version that doesn't exist, `promote.yml` fails and never touches production.
- A commit whose tests fail doesn't reach staging.

(The check pushes commits of its own and starts your workflow. It takes everything back, but don't
push while it runs.)

## Commands you'll use
`kubectl set image`, `kubectl rollout status`, `docker manifest inspect`, `curl`, `git push`.
