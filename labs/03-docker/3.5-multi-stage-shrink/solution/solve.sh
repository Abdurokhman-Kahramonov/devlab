#!/usr/bin/env bash
# Lab 3.5: build shop:fat as given, write the multi-stage Dockerfile, build shop:slim, write sizes.
set -euo pipefail
cd /home/learner/shop-src

# Maven Central refuses GitHub's runners now and then (429), for longer than a few retries take. So
# after a failure the Maven image gets Google's mirror of Maven Central in its settings, under the same
# name, and the Dockerfiles stay as a learner writes them. At the end the name goes back.
MAVEN=maven:3.9-eclipse-temurin-21-noble
# Docker forgets an image that has no name left, so the original gets a second one until then.
docker tag "$MAVEN" maven:original
trap 'docker tag maven:original "$MAVEN" && docker image rm maven:original >/dev/null' EXIT

use_mirror() {
  docker build -q -t "$MAVEN" - <<DOCKERFILE
FROM maven:original
RUN mkdir -p /root/.m2 && echo '<settings><mirrors><mirror><id>google</id><mirrorOf>central</mirrorOf><url>https://maven-central.storage-download.googleapis.com/maven2/</url></mirror></mirrors></settings>' >/root/.m2/settings.xml
DOCKERFILE
}

build() {
  local try
  for try in 1 2 3; do
    docker build "$@" && return 0
    [ "$try" -lt 3 ] || return 1
    echo "build failed (try $try of 3), trying again with a mirror of Maven Central" >&2
    use_mirror
    sleep $((try * 10))
  done
}

build -t shop:fat -f Dockerfile.fat .

cat >Dockerfile <<'DOCKERFILE'
# Stage 1: build the jar with Maven and the JDK.
FROM maven:3.9-eclipse-temurin-21-noble AS build
WORKDIR /src
COPY pom.xml .
COPY src ./src
RUN mvn -B -q -DskipTests package

# Stage 2: only the Java runtime and the jar.
FROM eclipse-temurin:21-jre-noble
RUN useradd --system --no-create-home shop
WORKDIR /app
COPY --from=build /src/target/shop.jar /app/shop.jar
USER shop
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/shop.jar"]
DOCKERFILE
chown learner:learner Dockerfile

build -t shop:slim .

mb() { echo $(($(docker save "$1" | wc -c) / 1000000)); }
printf 'fat=%s\nslim=%s\n' "$(mb shop:fat)" "$(mb shop:slim)" >/home/learner/answers/sizes.txt
chown learner:learner /home/learner/answers/sizes.txt
cat /home/learner/answers/sizes.txt
