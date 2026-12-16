# The same pipeline in GitLab CI

The second big name next to GitHub is **GitLab**: many companies run it on their own servers, with the
code, the pipelines and the registry in one place. Acme Tea Co. tries it out with the greeting app.

> This lab has a computer of its own, `gitlab`, with **6 GB of memory**, and it downloads about 1 GB
> the first time. If that is too much for yours, skip this lab: no other lab needs it.

| | |
|---|---|
| Web page | `http://<address of the VM gitlab>`, user `learner`, password `learner-devlab` |
| Project | `acme/hello`; your clone is in `~/hello` |
| Runner | One for all projects. Jobs run on this VM, where Go is installed |
| Production | The service `hello`, at `http://gitlab:8090/` inside the VM. `sudo deploy-hello <program> <version>` puts a new version there, and the runner may call it |

There is no pipeline yet, and production is empty.

## Your task
Write **`.gitlab-ci.yml`** in `~/hello` with three stages, and push it to `main`:

1. **`test`**: `go vet ./...` and `go test ./...`, for `main` and for merge requests.
2. **`build`**: only on `main`: `CGO_ENABLED=0 go build -o hello .`, and keep the program `hello` as an
   **artifact**.
3. **`deploy`**: only on `main`: `sudo deploy-hello hello "$CI_COMMIT_SHA"`, with the program of the
   stage before. It must **wait until a person starts it**.

Then start the deployment of the newest commit by hand.

## Done when
- The tests and the build of the newest commit on `main` are green, and `hello` is an artifact.
- Production runs the newest commit, and exactly the program from the artifact.
- After a push to `main`, the deployment waits. Production changes when somebody starts it.
- A merge request only runs the tests.
- When a test fails, nothing is built and nothing can be deployed.

(The check pushes commits of its own and takes them back. Don't push while it runs.)

## Commands you'll use
`git push`, `git switch`, `curl http://gitlab:8090/`, and the web page: **Build → Pipelines**,
**Build → Pipeline editor**.
