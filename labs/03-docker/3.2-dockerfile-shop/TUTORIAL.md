In lab 3.1 you ran images that others built. Now you build your own. A **Dockerfile** is a recipe:
start from a base image, add files, set who runs the program and how it starts. `docker build`
follows the recipe and produces an image you can run anywhere Docker runs. The practice image is
a tiny script called `hello`, so the shop task stays yours.

Press **Run it** to try each command in the terminal on the right.

## A first Dockerfile

Make a folder with a small program in it, a shell script that greets someone:

```run
mkdir -p ~/hello
```

```run
printf '#!/bin/sh\necho "hello, $NAME"\n' > ~/hello/hello.sh
```

Now the Dockerfile next to it (`printf` writes the lines; for your own files `nano` is easier):

```run
printf 'FROM alpine:3.25\nCOPY hello.sh /usr/local/bin/hello.sh\nRUN chmod 755 /usr/local/bin/hello.sh\nENV NAME=world\nENTRYPOINT ["/usr/local/bin/hello.sh"]\n' > ~/hello/Dockerfile
```

```run
cat ~/hello/Dockerfile
```

Every line is one **instruction**:

| Instruction | What it does |
|---|---|
| `FROM image` | The base image to start from; always first |
| `COPY src dest` | Copies files from the build folder into the image |
| `RUN command` | Runs a command while building (install packages, create users, set modes) |
| `ENV KEY=value` | Sets an environment variable for the program |
| `WORKDIR /path` | The folder later instructions and the program work in |
| `USER name` | The user later `RUN` steps and the container run as |
| `EXPOSE 8080` | Documents the port the program listens on (it doesn't publish it) |
| `ENTRYPOINT [...]` | The program the container starts |

```quiz
Which instruction says what the container starts?
- [x] `ENTRYPOINT` (or `CMD`)
- [ ] `RUN`
- [ ] `EXPOSE`
> `RUN` happens once, while building. `ENTRYPOINT` runs every time a container starts.
```

## Build it

`docker build -t NAME:TAG FOLDER` builds the Dockerfile in that folder. The folder is the
**build context**: `COPY` can only take files from it.

```run
docker build -t hello:1 ~/hello
```

```run
docker image ls hello
```

```run
docker run --rm hello:1
```

`-e` sets an environment variable for one container and overrides the `ENV` default:

```run
docker run --rm -e NAME=learner hello:1
```

Build again without changes: every step says `CACHED`, Docker reused what it built before.

```run
docker build -t hello:1 ~/hello
```

```quiz
Your Dockerfile has `COPY app.jar /app/app.jar` and you run `docker build -t app:1 ~/project`. Where must `app.jar` be?
- [x] In `~/project`, the build context
- [ ] Anywhere on the VM
- [ ] Already inside the base image
```

## Layers: what "FROM" means

An image is a stack of **layers**; each `COPY` or `RUN` adds one on top of the base image's
layers. `docker history` lists them, newest first:

```run
docker history hello:1
```

The layer IDs show it: your image starts with exactly the layers of `alpine:3.25`.

```run
docker image inspect alpine:3.25 | jq '.[0].RootFS.Layers'
```

```run
docker image inspect hello:1 | jq '.[0].RootFS.Layers'
```

```quiz
An image's first layers are the same as `alpine:3.25`'s layers. What does that tell you?
- [x] It was built `FROM alpine:3.25`
- [ ] It is a copy of `alpine:3.25` with nothing added
- [ ] Nothing: layers are random
```

## Who runs the program

Unless a Dockerfile says otherwise, the program runs as **root**:

```run
docker run --rm --entrypoint id hello:1
```

(`--entrypoint` starts another program from the image instead of its own.) If someone breaks into
a program that runs as root, they are root in the container, and a bug in the kernel or a careless
mount is all that stands between them and the VM. So images create a user of their own and switch
to it with `USER`. Alpine creates users with `adduser`, Ubuntu-based images (like the Java images)
with `useradd`:

```run
printf 'FROM hello:1\nRUN adduser -D -H greeter\nUSER greeter\n' > ~/hello/Dockerfile.user
```

`-f` picks a Dockerfile with another name:

```run
docker build -t hello:2 -f ~/hello/Dockerfile.user ~/hello
```

```run
docker run --rm --entrypoint id hello:2
```

```run
docker image inspect -f '{{.Config.User}}' hello:2
```

```quiz
Why should an image switch to its own user with `USER`?
- [x] So a break-in into the program doesn't get root
- [ ] Because root can't run Java
- [ ] Because `EXPOSE` only works for normal users
```

## PID 1 and stopping cleanly

`docker stop` sends `SIGTERM` to the container's **PID 1**, its first process, waits 10 seconds,
then sends `SIGKILL`. A program that handles `SIGTERM` closes its connections and exits; a killed
one just dies. The exit code tells which: **143** = ended on SIGTERM (128 + 15), **137** = killed
(128 + 9).

Here a shell is PID 1 and runs `sleep`. A shell doesn't pass the signal on, so Docker has to wait:

```run
docker run -d --name shellform alpine:3.25 sh -c 'sleep 600; echo done'
```

```run
docker exec shellform ps
```

```run
time docker stop shellform
```

```run
docker inspect -f '{{.State.ExitCode}}' shellform
```

Now a program that handles SIGTERM itself is PID 1 (a short Python script; Java does the same on
its own):

```run
docker run -d --name execform python:3.13-slim python -c "import signal, sys, time; signal.signal(signal.SIGTERM, lambda *a: sys.exit(143)); time.sleep(600)"
```

```run
time docker stop execform
```

```run
docker inspect -f '{{.State.ExitCode}}' execform
```

In a Dockerfile the difference is the brackets:

| Form | What runs as PID 1 |
|---|---|
| `ENTRYPOINT ["java", "-jar", "app.jar"]` (exec form) | `java` itself: it gets the signal |
| `ENTRYPOINT java -jar app.jar` (shell form) | `/bin/sh -c "java -jar app.jar"`: the shell gets it |

```quiz
`docker stop` took 10 seconds and the exit code is 137. What happened?
- [x] PID 1 didn't end on SIGTERM, so Docker killed it with SIGKILL
- [ ] The program shut down cleanly
- [ ] The container ran out of memory
```

## JRE or JDK

Java comes in two kinds of images. A **JDK** has the compiler (`javac`) and tools to build Java
code; a **JRE** only runs it. To run a finished jar, the JRE is enough: smaller, and fewer tools
in the image for an attacker.

```run
docker image ls eclipse-temurin
```

```run
docker run --rm eclipse-temurin:21-jre-noble java -version
```

```run
docker run --rm eclipse-temurin:21-jre-noble ls /opt/java/openjdk/bin
```

No `javac` in there. (`maven:3.9-eclipse-temurin-21-noble`, also on the VM, has a JDK; lab 3.5
uses it to build.) Java programs run with `java -jar FILE.jar`.

```quiz
You only need to run `shop.jar`. Which base image fits?
- [x] `eclipse-temurin:21-jre-noble`
- [ ] `maven:3.9-eclipse-temurin-21-noble`
- [ ] `alpine:3.25`, which has no Java
```

## Clean up

```run
docker rm -f shellform execform
```

```run
docker image rm hello:1 hello:2
```

Now open **Practice** and write the shop's Dockerfile.
