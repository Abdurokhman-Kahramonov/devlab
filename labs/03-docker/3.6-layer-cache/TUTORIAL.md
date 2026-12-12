Docker builds an image step by step, and it keeps the result of every step in its **build
cache**. A step that hasn't changed is taken from the cache in no time. Whether it has changed
depends on the order of your Dockerfile and on what you send to Docker. In this lesson you build a
small practice image in `~/cache-demo`; the blog is your task afterwards.

Press **Run it** to try each command in the terminal on the right.

## A slow step

Make a folder with a "dependency list" and an "app". The `RUN` step stands in for a slow
`pip install`: it sleeps 5 seconds:

```run
mkdir -p ~/cache-demo && cd ~/cache-demo
```

```run
printf 'lib-a==1.0\n' > ~/cache-demo/deps.txt && printf 'version 1\n' > ~/cache-demo/app.txt
```

```run
printf 'FROM alpine:3.25\nWORKDIR /app\nCOPY . .\nRUN sleep 5 && cp deps.txt /installed.txt\nCMD ["cat", "app.txt"]\n' > ~/cache-demo/Dockerfile
```

```run
time docker build -q -t cache:1 ~/cache-demo
```

Build again without changing anything: every step comes from the cache:

```run
time docker build -q -t cache:1 ~/cache-demo
```

## One change, everything again

Now change only the app, not the dependencies:

```run
printf 'version 2\n' > ~/cache-demo/app.txt
```

```run
time docker build -q -t cache:1 ~/cache-demo
```

Five seconds again. `COPY . .` copied a changed file, so that step changed, and **every step
after a changed step** runs again, the slow install included. `--progress=plain` shows which
steps were `CACHED`:

```run
printf 'version 3\n' > ~/cache-demo/app.txt
```

```run
docker build --progress=plain -t cache:1 ~/cache-demo 2>&1 | grep -E '^#[0-9]+ (\[|CACHED|DONE)'
```

```quiz
A Dockerfile has `COPY . .` and then `RUN pip install -r requirements.txt`. You change one HTML template. What happens on the next build?
- [x] `COPY . .` and every step after it run again, `pip install` too
- [ ] Only the template is copied again; `pip install` comes from the cache
- [ ] Nothing: templates aren't part of the build
```

## Rarely changed first

Copy the dependency list on its own, install, and copy the rest of the code last:

```run
printf 'FROM alpine:3.25\nWORKDIR /app\nCOPY deps.txt .\nRUN sleep 5 && cp deps.txt /installed.txt\nCOPY . .\nCMD ["cat", "app.txt"]\n' > ~/cache-demo/Dockerfile
```

```run
docker build -q -t cache:2 ~/cache-demo
```

```run
printf 'version 4\n' > ~/cache-demo/app.txt
```

```run
time docker build -q -t cache:2 ~/cache-demo
```

```run
docker build --progress=plain -t cache:2 ~/cache-demo 2>&1 | grep -E '^#[0-9]+ (\[|CACHED|DONE)'
```

The install step is `CACHED`; only the last `COPY` ran. Change `deps.txt` and the install runs
again, as it should.

```run
docker run --rm cache:2
```

## The build context

`docker build ~/cache-demo` first sends the whole folder to Docker: the **build context**. A
big file in the folder makes every build slower, even if no step uses it, and `COPY . .` puts it
into the image:

```run
head -c 50000000 /dev/urandom > ~/cache-demo/big.bin
```

```run
docker build --progress=plain -t cache:2 ~/cache-demo 2>&1 | grep 'transferring context'
```

```run
docker run --rm cache:2 ls -l /app
```

## .dockerignore

A `.dockerignore` file next to the Dockerfile lists what not to send, one pattern per line, like
`.gitignore`. Build into a fresh folder copy to see the real context size (Docker only sends
changes for a folder it has seen before):

```run
printf 'big.bin\n' > ~/cache-demo/.dockerignore
```

```run
cp -a ~/cache-demo ~/cache-demo2
```

```run
docker build --progress=plain -t cache:3 ~/cache-demo2 2>&1 | grep 'transferring context'
```

```run
docker run --rm cache:3 ls -l /app
```

`big.bin` stayed out of the context and out of the image. In a real project the list has things
like `.git/`, `.venv/`, `node_modules/`, local databases and `.env` files.

```quiz
Why does a missing `.dockerignore` make builds slow even when every step is cached?
- [x] Docker still receives the whole folder as the build context before the first step
- [ ] The cache is turned off without it
- [ ] Docker compresses every file twice
```

## Clean up

```run
docker image rm cache:1 cache:2 cache:3
```

```run
cd ~ && rm -rf ~/cache-demo ~/cache-demo2
```

Now open **Practice** and speed up the blog's build.
