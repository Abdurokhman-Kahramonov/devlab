# Run and manage containers

Acme Tea Co. moved to a server with **Docker** on it (the VM `docker`). Two things are waiting:

- The new home page is in `~/site/index.html`. The owner wants it online with the official
  **nginx** image, set up so it can't eat the whole server and comes back by itself.
- The last admin left an old container, `legacy-app`, running. Before anyone deletes it, two
  tokens must be saved: one it printed to its **log** when it started, and one in the file
  `/srv/secret.txt` **inside** the container.

The images you need are already on the VM (`docker image ls`); nothing has to be downloaded.

## Your task
1. Create a named **volume** `site` and run nginx (`nginx:1.30-alpine`) as a container named
   **`web`**:
   - port **8080** of the VM goes to port 80 in the container, on every address of the VM;
   - restart policy **`unless-stopped`**;
   - at most **128 MB** of memory and **half a CPU** (`0.5`);
   - the volume `site` mounted at `/usr/share/nginx/html` (where nginx looks for pages).
2. Put `~/site/index.html` into the volume, unchanged, so `http://<VM address>:8080/` shows it.
3. Save the token from `legacy-app`'s log in `~/answers/log-token.txt` and the token in its
   `/srv/secret.txt` in `~/answers/secret-token.txt` (just the token, one line each).
4. Remove the container `legacy-app`.

## Done when
- A container named `web` is running from the image `nginx:1.30-alpine` that is on the VM.
- `web` publishes container port 80 on port 8080 of every VM address (not only `127.0.0.1`).
- Its restart policy is `unless-stopped` (`always` also passes, with a note), its memory limit
  128 MB and its CPU limit 0.5.
- It has the named volume `site` (not a folder of the VM) mounted at `/usr/share/nginx/html`.
- `http://<VM address>:8080/` gives exactly `~/site/index.html`, and that file is stored in the
  volume `site` itself (the check reads the volume with a container of its own).
- `~/answers/log-token.txt` and `~/answers/secret-token.txt` hold the right tokens.
- There is no container named `legacy-app`.

## Commands you'll use
`docker ps -a`, `docker logs`, `docker exec`, `docker rm -f`, `docker volume create`,
`docker run -d --name … -p … --restart … --memory … --cpus … -v …`, `docker cp`,
`docker inspect`, `curl`, `hostname -I`.
