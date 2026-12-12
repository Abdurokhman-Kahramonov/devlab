An image ships everything that is in it: to every server that pulls it, and to anyone who breaks
into a container started from it. A Java app needs a JDK and Maven to **build**, but only a JRE
to **run**. A **multi-stage build** builds in one stage and copies only the result into a small
final image. In this lesson you practise with tiny images in `~/stages`; the shop is your task
afterwards.

Press **Run it** to try each command in the terminal on the right.

## How big is an image?

`docker image ls` shows two sizes. **CONTENT SIZE** is the compressed size: what `docker push`
and `docker pull` move over the network. **DISK USAGE** is what it takes on this VM, unpacked
plus compressed. This course compares images by CONTENT SIZE:

```run
docker image ls eclipse-temurin
```

```run
docker image ls maven
```

The Maven image (Maven + a full JDK) is more than twice the size of the JRE image, and it has a
compiler in it.

## Every layer stays

Make a practice folder and an image whose build leaves a 30 MB "tool" behind next to its small
result:

```run
mkdir -p ~/stages && cd ~/stages
```

```run
printf 'FROM alpine:3.25\nRUN head -c 30000000 /dev/urandom > /tools.bin && echo "result 42" > /result.txt\nCMD ["cat", "/result.txt"]\n' > ~/stages/Dockerfile.one
```

```run
docker build -q -t stages:one -f ~/stages/Dockerfile.one ~/stages
```

```run
docker image ls stages
```

Deleting the file in a later step doesn't help: each `RUN` adds a layer on top, and the layer
with the 30 MB is still part of the image. The `rm` only hides it:

```run
printf 'FROM stages:one\nRUN rm /tools.bin\n' > ~/stages/Dockerfile.rm
```

```run
docker build -q -t stages:rm -f ~/stages/Dockerfile.rm ~/stages
```

```run
docker image ls stages
```

```run
docker history stages:rm
```

```quiz
A Dockerfile downloads a 200 MB SDK in one `RUN` and deletes it in the next `RUN`. How big is the image?
- [x] Still about 200 MB bigger: the layer with the SDK stays in the image
- [ ] As small as if the SDK was never downloaded
- [ ] 400 MB, because the delete is a copy too
```

## Two stages

Each `FROM` starts a new **stage** with a fresh filesystem. Only the last stage becomes the
image; `COPY --from=<stage>` takes files from an earlier one:

```run
printf 'FROM alpine:3.25 AS build\nRUN head -c 30000000 /dev/urandom > /tools.bin && echo "result 42" > /result.txt\n\nFROM alpine:3.25\nCOPY --from=build /result.txt /result.txt\nCMD ["cat", "/result.txt"]\n' > ~/stages/Dockerfile
```

```run
cat ~/stages/Dockerfile
```

```run
docker build -q -t stages:multi ~/stages
```

```run
docker image ls stages
```

```run
docker run --rm stages:multi
```

Same result, and the 30 MB stayed behind in the build stage.

```quiz
Which stage of a multi-stage Dockerfile becomes the image?
- [x] The last one
- [ ] The first one
- [ ] All of them, merged
```

## Measuring the compressed size yourself

`docker save` writes an image as an archive of its compressed layers; counting its bytes gives
the CONTENT SIZE (devlab's checks measure it this way):

```run
docker save stages:one | wc -c
```

```run
docker save stages:multi | wc -c
```

`docker image ls` shows MB as millions of bytes, so 34567890 bytes is about `35MB`.

## What is really inside

`docker export` writes a container's whole filesystem as a tar archive. Listing it shows every
file in the image, even in images without a shell:

```run
docker create --name peek stages:multi
```

```run
docker export peek | tar -t | grep -E 'tools.bin|result.txt' || echo "no match"
```

```run
docker rm peek
```

Only `result.txt` is there.

## Building just one stage

`--target` stops at a named stage, which helps when the build fails and you want to look around
inside it:

```run
docker build -q --target build -t stages:build ~/stages
```

```run
docker run --rm stages:build ls -l /tools.bin
```

```quiz
In the shop's multi-stage build, which image should the final stage start FROM?
- [x] `eclipse-temurin:21-jre-noble`: running the jar needs only a JRE
- [ ] `maven:3.9-eclipse-temurin-21-noble`: it built the jar
- [ ] The build stage, so the jar is already there
```

## Clean up

```run
docker image rm stages:one stages:rm stages:multi stages:build
```

```run
cd ~ && rm -rf ~/stages
```

Now open **Practice** and slim the shop down.
