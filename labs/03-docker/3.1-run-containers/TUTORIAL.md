**Docker** runs programs in **containers**: each one gets its own files, its own processes and its
own network, but they all share the VM's Linux kernel. A container starts in a second and leaves
nothing behind when you remove it. In this lesson you run, inspect, limit and remove containers,
publish a port and keep data in a volume. The practice uses names like `demo` and port 8081, so
the real task (`web`, port 8080) stays untouched.

Press **Run it** to try each command in the terminal on the right.

## Images and containers

An **image** is a read-only package: a small Linux file system plus the program and its settings.
A **container** is a running copy of an image. One image can run as many containers.

The images for this module are already on the VM:

```run
docker image ls
```

`learner` is in the `docker` group, so you don't need `sudo` for `docker`. Run a command in a fresh
container from the `alpine` image (a tiny Linux); `--rm` removes the container when it ends:

```run
docker run --rm alpine:3.25 echo "hello from a container"
```

Inside, it is a different Linux: Alpine, not the VM's Ubuntu.

```run
docker run --rm alpine:3.25 cat /etc/os-release
```

```quiz
What is the difference between an image and a container?
- [x] An image is the read-only package; a container is a running copy of it
- [ ] They are two names for the same thing
- [ ] A container is a small virtual machine with its own kernel
> One image, many containers: each gets its own writable layer on top of the image.
```

## Containers in the background

`-d` (detached) starts the container and gives you the prompt back. `--name` gives it a name you
choose; without one Docker invents a name like `brave_turing`.

```run
docker run -d --name practice alpine:3.25 sleep 600
```

`docker ps` lists running containers, `docker ps -a` also the stopped ones:

```run
docker ps
```

```run
docker ps -a
```

Look at the `STATUS` column: `Up 5 seconds` is running, `Exited (0)` stopped with exit code 0.

```quiz
A container is missing from `docker ps` but shows up in `docker ps -a`. What does that mean?
- [x] It exists but is stopped
- [ ] It was removed
- [ ] It runs on another machine
```

## Logs and commands inside

Everything a container's main program prints goes to its **log**:

```run
docker run -d --name talker alpine:3.25 sh -c 'echo "talker started"; echo "user count: 42"; sleep 600'
```

```run
docker logs talker
```

`docker exec` runs another command **inside** a running container, for example to read a file
that only exists there:

```run
docker exec talker ls /
```

```run
docker exec talker cat /etc/hostname
```

`docker exec -it talker sh` opens a shell inside (`-it`: interactive, with a terminal); type
`exit` to leave it. The container keeps running.

```quiz
Where do you find what a container printed when it started?
- [x] `docker logs <name>`
- [ ] `/var/log/syslog` on the VM
- [ ] `docker ps -a`
```

## Stop and remove

`docker stop` asks the main program to end (it sends the signal `SIGTERM`, and after 10 seconds
`SIGKILL`). A stopped container still exists, with its files, until you remove it:

```run
docker stop practice
```

That took about 10 seconds: `sleep` ignored the polite signal, so Docker waited and then killed
it. Lab 3.2 shows why and how a program should handle it.

```run
docker rm practice
```

`docker rm -f` does both at once:

```run
docker rm -f talker
```

```run
docker ps -a
```

```quiz
You need a token that is stored inside a container, and the container must be removed. What is the right order?
- [x] Read the token with `docker exec` (or `docker logs`), then `docker rm -f`
- [ ] `docker rm -f`, then `docker exec`
- [ ] `docker stop`, then `docker exec`
> `docker exec` needs a running container, and after `docker rm` its files are gone for good.
```

## Publish a port

A container has its own network: nginx listening on port 80 inside is not port 80 of the VM.
`-p VM_PORT:CONTAINER_PORT` **publishes** a port: Docker forwards the VM's port to the container.

```run
docker run -d --name demo -p 8081:80 nginx:1.30-alpine
```

```run
curl -s http://localhost:8081/ | head -n 4
```

Other machines reach the VM by its own address, the first one `hostname -I` prints:

```run
hostname -I
```

```run
curl -s http://$(hostname -I | cut -d' ' -f1):8081/ | head -n 4
```

`docker port` shows what is published:

```run
docker port demo
```

`0.0.0.0:8081` means **every** IPv4 address of the VM. `-p 127.0.0.1:8081:80` would publish it on
`127.0.0.1` only: reachable from the VM itself, not from other machines.

Good to know: Docker writes its own firewall rules for published ports, so a firewall like `ufw`
on the VM does **not** block them. Publish only what must be reachable.

```quiz
`-p 9000:80`: which port do visitors use, and where does nginx listen?
- [x] Visitors use 9000 on the VM; nginx listens on 80 inside the container
- [ ] Visitors use 80; nginx listens on 9000
- [ ] Both are 9000
```

## Limit memory and CPU

Without limits, one container can use all the VM's memory and CPU. `--memory` caps memory (`m` =
megabytes; a container that goes over is killed), `--cpus` caps CPU time (`0.25` = a quarter of
one CPU):

```run
docker run -d --name limited --memory 64m --cpus 0.25 alpine:3.25 sleep 600
```

`docker stats` shows use and limits (`--no-stream`: once, not live):

```run
docker stats --no-stream
```

`docker inspect` shows every setting of a container. `-f` picks fields; Docker stores memory in
bytes and CPUs in billionths of a CPU:

```run
docker inspect -f '{{.HostConfig.Memory}} {{.HostConfig.NanoCpus}}' limited
```

Options are fixed when a container is created. To change one, remove the container and run it
again with the new options.

```quiz
`docker inspect` shows `"Memory": 67108864`. Which option was used?
- [x] `--memory 64m` (64 × 1024 × 1024 bytes)
- [ ] `--memory 67m`
- [ ] `--cpus 0.64`
```

## Restart policies

A **restart policy** tells Docker what to do when the container's program ends, or when Docker
itself starts again (for example after a reboot):

| Policy | What it does |
|---|---|
| `no` (default) | Never restart |
| `on-failure` | Restart only when the program exits with an error |
| `always` | Always restart, even a container you stopped yourself, once Docker restarts |
| `unless-stopped` | Always restart, except after you stopped it with `docker stop` |

```run
docker run -d --name keeper --restart unless-stopped alpine:3.25 sleep 600
```

```run
docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' keeper
```

```quiz
A web server must come back after a crash and after a reboot, but stay down when you stop it for maintenance. Which policy?
- [x] `unless-stopped`
- [ ] `always`
- [ ] `on-failure`
```

## Volumes keep data

Files written inside a container disappear with the container. A **volume** is storage that Docker
keeps apart from containers; you mount it at a path inside.

```run
docker volume create practice-data
```

Write a file into the volume from one container, then read it from a brand new one:

```run
docker run --rm -v practice-data:/data alpine:3.25 sh -c 'echo "kept" > /data/note.txt'
```

```run
docker run --rm -v practice-data:/data alpine:3.25 cat /data/note.txt
```

```run
docker volume ls
```

`-v NAME:/path` mounts a **named volume**. `-v /home/learner/folder:/path` (a path starting with
`/`) mounts a **folder of the VM** instead: a **bind mount**. Bind mounts are handy while you
develop; for a server's data a named volume is cleaner, because Docker manages it.

```quiz
Which option mounts a named volume `shopdata` at `/var/lib/shop`?
- [x] `-v shopdata:/var/lib/shop`
- [ ] `-v /shopdata:/var/lib/shop`
- [ ] `-p shopdata:/var/lib/shop`
> A name without a leading `/` is a volume; a path is a bind mount.
```

## Copy files in and out

`docker cp` copies between the VM and a container, in either direction:

```run
echo '<h1>Practice page</h1>' > ~/practice.html
```

```run
docker cp ~/practice.html demo:/usr/share/nginx/html/index.html
```

```run
curl -s http://localhost:8081/
```

`demo` has no volume, so this page lives in the container and dies with it. When a **new, empty**
volume is mounted on a path where the image already has files, Docker first copies the image's
files into the volume; a file you then copy to that path lands in the volume.

```quiz
`docker cp page.html web:/usr/share/nginx/html/index.html`, and a volume is mounted at `/usr/share/nginx/html`. Where does the file end up?
- [x] In the volume, so it survives `docker rm web`
- [ ] Only in the container's own layer
- [ ] On the VM in `/usr/share/nginx/html`
```

## Read a container's settings

`docker inspect` prints JSON. `jq` picks parts of it, which is often easier than `-f`:

```run
docker inspect demo | jq '.[0].HostConfig.PortBindings'
```

```run
docker inspect demo | jq '.[0].Mounts'
```

```run
docker inspect demo | jq '.[0].Config.Image, .[0].State.Status'
```

## Clean up

Remove the practice containers and the volume (a volume in use can't be removed):

```run
docker rm -f demo limited keeper
```

```run
docker volume rm practice-data
```

```run
docker ps -a
```

Now open **Practice** and set up `web` for Acme Tea Co.
