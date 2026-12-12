# Shrink an image with a multi-stage build

A colleague containerized the shop "the quick way": `~/shop-src/Dockerfile.fat` builds the jar
with Maven and runs it in the same image. It works, but every server that pulls it downloads
Maven, a whole JDK, the source and every library Maven fetched, and an attacker who gets into
the container finds a compiler waiting. Build the same shop from the same source into a small
image that holds only the Java runtime and the jar.

`~/shop-src` holds the shop's source (`pom.xml`, `src/main`). `mvn -B -q -DskipTests package`
builds `target/shop.jar`. The Maven image `maven:3.9-eclipse-temurin-21-noble` and the runtime
image `eclipse-temurin:21-jre-noble` are already on the VM; Maven downloads the libraries from
the internet during the build (a minute or two).

## Your task
1. Build `shop:fat` from `Dockerfile.fat`, as it is.
2. Write `~/shop-src/Dockerfile` as a **multi-stage** build: a first stage that builds the jar
   with Maven, and a final stage on `eclipse-temurin:21-jre-noble` that copies **only the jar**
   from it, runs as a user other than root and starts the shop. Build it as `shop:slim`.
3. Compare the two sizes, the **CONTENT SIZE** column of `docker image ls`, in MB, and write them
   to `~/answers/sizes.txt`:

   ```
   fat=<MB>
   slim=<MB>
   ```

## Done when
- `shop:fat` and `shop:slim` exist, and `shop:fat` is built from `Dockerfile.fat`.
- `shop:slim` is at most half the size of `shop:fat` and at most 250 MB (compressed size, the
  CONTENT SIZE column; the check measures it with `docker save shop:slim | wc -c`).
- `shop:slim` holds no build tools or source: no `javac`, no Maven, no `/root/.m2`, no
  `src/main/java`.
- It runs as a user other than root, and a fresh container from it is healthy within 90 s.
- It is built from **this** source: it serves `/build-id.txt` from `src/main/resources/static`
  (the released jar doesn't have that file).
- `~/answers/sizes.txt` has `fat=` and `slim=` within 10 % of the measured sizes.

## Commands you'll use
`docker build -t … -f …`, `docker image ls`, `docker history`, `docker run --rm`, `nano`.
