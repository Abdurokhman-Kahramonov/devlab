# A Dockerfile for the shop

The team wants to ship the shop as a **container image** instead of installing Java on every
server. The released jar is in `~/shop/shop.jar`; there is no Dockerfile yet. The shop listens on
port 8080 and answers `/actuator/health` once it is up (about 20–40 seconds).

## Your task
1. Write `~/shop/Dockerfile`:
   - based on the Java **runtime** image that is on the VM, `eclipse-temurin:21-jre-noble`;
   - the jar copied into the image;
   - the shop runs as a **user of its own**, not as root;
   - it documents port **8080** (`EXPOSE`);
   - it starts the shop with an **exec-form** `ENTRYPOINT` (`["java", "-jar", …]`), so java itself
     is the container's main process and stops cleanly on `docker stop`.
2. Build it as the image **`shop:1.0`**.
3. Run it as a container named **`shop`** that publishes port **8080** of the VM.

## Done when
- The image `shop:1.0` exists, built FROM `eclipse-temurin:21-jre-noble` (the check compares the
  image's layers with that image's, so a JDK base doesn't count).
- It runs as a user other than root, declares port 8080 and starts java in exec form (the check
  reads the start command from the image).
- A **new** container that the check starts from `shop:1.0` (without any options) is healthy within
  90 seconds and is the released shop (`GET /` says `shop 0.1.0 on …`).
- In that container `java` is PID 1, and `docker stop` ends it in under 5 seconds with exit code
  143 (a clean shutdown), not after 10 seconds with 137 (killed).
- Your container `shop` runs from `shop:1.0`, and `http://<VM address>:8080/api/products` lists
  the products.

## Commands you'll use
`nano ~/shop/Dockerfile`, `docker build -t shop:1.0 ~/shop`, `docker image ls`,
`docker image inspect`, `docker history`, `docker run -d --name shop -p 8080:8080 shop:1.0`,
`docker logs -f shop`, `docker stop`, `docker rm -f`, `curl`.
