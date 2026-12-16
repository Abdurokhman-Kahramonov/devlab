# Build once, keep it in a registry

The pipeline of `acme/hello` tests every change. But the program that runs in production is still
built by hand on somebody's laptop, and nobody can say which version it is.

From now on the pipeline builds it: **one image for every commit on `main`**, named after the
commit, kept in a registry. What was tested is what will run.

| | |
|---|---|
| Web page | `http://<address of the VM ci>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/hello`; your clone is in `~/hello` (it has the workflow and a `Dockerfile`) |
| Registry | `ci:3000`, part of the same Git server; the image is called `ci:3000/acme/hello` |

In this lab `main` isn't protected, so you can push to it directly.

## Your task
1. On the web page, create an **access token** for yourself that may write packages, and store it as
   the **secret `REGISTRY_TOKEN`** of the repository `acme/hello`. The token must not be in any file
   or log.
2. Add a job **`image`** to `.github/workflows/ci.yml`. It
   - starts only when the tests were green, and only on `main`, never for a pull request;
   - builds the program (`CGO_ENABLED=0 go build -o hello .`) and the image from the `Dockerfile`,
     with the build argument **`VERSION`** set to the **commit** (`github.sha`);
   - pushes it as **`ci:3000/acme/hello:<commit>`**, the full 40 characters.

## Done when
- The newest run on `main` is green, and the image of that commit is in the registry.
- A new commit on `main` gets its own image, and the app in it names the commit as its version.
- A commit whose tests fail gets **no** image, and neither does a pull request.
- Neither a token nor your password is in the repository or in the logs.

(The check pushes commits of its own to `main` and takes them back. Pull and push before you click
Check, and don't push while it runs.)

## Commands you'll use
`git commit`, `git push`, `docker build --build-arg`, `docker login --password-stdin`,
`docker push`, `docker run`, `curl`.
