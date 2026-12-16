# The same pipeline in Jenkins

A company that Acme Tea Co. works with has used **Jenkins** for ten years, like a great many others.
You are asked to bring the greeting app's pipeline there: test, build one image, keep it in the
registry, and ask a person before it is released.

| | |
|---|---|
| Jenkins | `http://<address of the VM ci>:8080`, user `learner`, password `learner-devlab` |
| Job | `hello`: it reads the file **`Jenkinsfile`** from `main` of `acme/hello`. You start it with **Build Now** |
| Git server | `http://<address of the VM ci>:3000`, same user; your clone is in `~/hello` |
| Credentials in Jenkins | `registry`: a user name and a token for the registry `ci:3000` |

Go and Docker are installed where the job runs. There is no `Jenkinsfile` yet.

## Your task
Write the `Jenkinsfile` in `~/hello`, push it to `main`, and build. It has three stages:

1. **`Test`**: `go vet ./...` and `go test ./...`
2. **`Image`**: build the program (`CGO_ENABLED=0 go build -o hello .`) and the image, with the build
   argument `VERSION` set to the commit, and push it as **`ci:3000/acme/hello:<commit>`**. Log in with
   the credentials `registry`; the token must not be in the file or in the log.
3. **`Release`**: first **ask a person** (`input`). After *yes*, give the same image the second name
   **`ci:3000/acme/hello:released`** and push that.

Then build the newest commit and release it.

## Done when
- The image of the newest commit on `main` is in the registry, and `released` is the same image.
- A new commit gets its image, and then the build **waits** for an answer; `released` hasn't moved.
- After *yes*, `released` is the new image and the build is green.
- A commit whose tests fail gets no image and no question.
- The token is neither in the repository nor in the logs.

(The check pushes commits of its own, starts builds and takes everything back. Don't push or build
while it runs.)

## Commands you'll use
`git push`, `docker build`, `docker login --password-stdin`, `docker tag`, `docker push`, and the
web page of Jenkins (Build Now, Console Output).
