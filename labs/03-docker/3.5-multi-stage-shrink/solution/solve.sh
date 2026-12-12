#!/usr/bin/env bash
# Lab 3.5: build shop:fat as given, write the multi-stage Dockerfile, build shop:slim, write sizes.
set -euo pipefail
cd /home/learner/shop-src

# Maven Central now and then can't be reached for a while (spike (g); seen again in CI: the parent
# POM failed twice within a minute): up to three tries, with a pause.
build() {
  local try
  for try in 1 2 3; do
    docker build "$@" && return 0
    [ "$try" -lt 3 ] || return 1
    echo "build failed (try $try of 3), trying again in $((try * 20)) s" >&2
    sleep $((try * 20))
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
