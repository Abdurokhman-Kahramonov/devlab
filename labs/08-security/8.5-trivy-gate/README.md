# Stop images with known holes

Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

The pipeline of `acme/hello` builds an image for every commit on `main` and pushes it to the
registry. Last week Sam wanted a shell in the container and changed the base image. Nobody asked how
old it was. The tests are green, the image is in the registry, and it contains programs with
**known, published security holes**.

From now on the pipeline looks into every image **before** it goes to the registry, and stops when
it finds such a hole.

| | |
|---|---|
| Web page | `http://<address of the VM ci>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/hello`; your clone is in `~/hello`. You may push to `main` directly |
| Registry | `ci:3000`; the images are called `ci:3000/acme/hello:<commit>` |
| Scanner | **Trivy**, installed for you and for the pipeline. It works offline, with a list of known holes that is already on the VM |

## Your task
1. Scan the newest image with Trivy and see what is wrong with it.
2. Add a scan to the pipeline in `.github/workflows/ci.yml`. It looks at the image that was just
   built, and the run turns **red** if the image has a hole of severity **HIGH or CRITICAL** for
   which a **fix** exists. Nothing of such an image may reach the registry, under any name.
3. Fix the image: the `Dockerfile` needs a base without these holes. The app doesn't need a shell.

Keep the way the pipeline builds: first the program `hello`, then the image from the `Dockerfile`,
with the build argument `VERSION`.

## Done when
- The newest run on `main` is green and its image is in the registry.
- That image has no HIGH or CRITICAL hole with a fix, and the app still runs in it.
- A commit with a clean base image is green and gets its image.
- A commit with an old base image is red, also if its worst hole is only HIGH, and nothing of it is in
  the registry. A list of ignored holes doesn't help: the check uses other old images than Sam.

(The check pushes commits of its own to `main` and takes them back. Pull and push before you click
Check, and don't push while it runs.)

## Commands you'll use
`trivy image`, `docker build`, `nano`, `git commit`, `git push`.
