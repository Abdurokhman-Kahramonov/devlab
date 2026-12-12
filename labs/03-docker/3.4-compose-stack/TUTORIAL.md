A real application is rarely one container: the shop needs a database, a cache and a web server
in front. Starting them by hand means long `docker run` lines in the right order, every time.
**Docker Compose** describes all of them in one file, `compose.yaml`, and starts or stops the
whole set with one command. In this lesson you build a small practice stack in `~/demo` (nginx on
port 8081 and Redis); the shop's stack in `~/stack` is your task afterwards.

Press **Run it** to try each command in the terminal on the right.

## A compose file

Make a folder for the practice project. The folder's name becomes the **project name**:

```run
mkdir -p ~/demo && cd ~/demo
```

Secrets go in a `.env` file next to `compose.yaml`; Compose fills in `${NAME}` from it:

```run
printf 'REDIS_PASSWORD=practice-only-123\n' > ~/demo/.env
```

Now the file itself. Each entry under `services:` becomes one container; the keys are the same
things you passed to `docker run`:

```run
printf 'services:\n  web:\n    image: nginx:1.30-alpine\n    ports:\n      - "8081:80"\n    depends_on:\n      cache:\n        condition: service_healthy\n    restart: unless-stopped\n\n  cache:\n    image: redis:8-alpine\n    command: ["redis-server", "--requirepass", "${REDIS_PASSWORD}"]\n    volumes:\n      - cachedata:/data\n    healthcheck:\n      test: ["CMD-SHELL", "redis-cli -a \\"$$REDIS_PASSWORD\\" ping | grep -q PONG"]\n      interval: 2s\n      retries: 15\n    environment:\n      REDIS_PASSWORD: ${REDIS_PASSWORD}\n    restart: unless-stopped\n\nvolumes:\n  cachedata:\n' > ~/demo/compose.yaml
```

```run
cat ~/demo/compose.yaml
```

| Key | What it does |
|---|---|
| `image:` / `build:` | Run an image, or build one from a folder with a Dockerfile |
| `ports:` | Publish ports, like `-p` |
| `environment:` | Environment variables, like `-e` |
| `volumes:` | Named volumes (`name:/path`) or files and folders of the VM (`./file:/path`) |
| `command:` | Replace the image's default command |
| `healthcheck:` | A command Docker runs every few seconds to see if the service is healthy |
| `depends_on:` | Start this service after the ones listed |
| `restart:` | Restart policy, like `--restart` |

`$$` in the healthcheck means a literal `$`: the variable is read inside the container, so the
password isn't copied into the healthcheck command.

```quiz
Where does `${REDIS_PASSWORD}` in `compose.yaml` get its value?
- [x] From `.env` in the same folder (or the shell's environment)
- [ ] From the Redis image
- [ ] Compose asks for it when you start
```

## Check before you start

`docker compose config` reads the file, fills in `.env`, and prints the result. A typo or a wrong
indent shows up here with its line, before anything runs:

```run
cd ~/demo && docker compose config
```

YAML cares about indentation: two spaces per level, never tabs.

## Up

`docker compose up -d` creates a network for the project, the volume, and the containers, in
`depends_on` order. `--wait` returns once every service is running and healthy:

```run
cd ~/demo && docker compose up -d --wait
```

```run
cd ~/demo && docker compose ps
```

```run
curl -s http://localhost:8081/ | head -n 4
```

Containers are named `<project>-<service>-1`. Compose also labels them with the project and the
folder it was started in, and that's how it finds them again:

```run
docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.project.working_dir"}}' demo-web-1
```

```quiz
You start a container by hand with `docker run --name demo-web-1 ...`. Does Compose treat it as part of the project?
- [x] No: it has no compose labels
- [ ] Yes: the name is enough
- [ ] Only after `docker compose restart`
```

## Services find each other by name

Every project gets its own network, and on it each service's name is a host name. From `web`,
the cache is simply `cache`:

```run
cd ~/demo && docker compose exec web ping -c 2 cache
```

That's why a config inside the stack uses service names (`http://shop:8080`, `db:5432`), never
`localhost`: inside a container, `localhost` is that container itself.

Only `web` publishes a port. Redis is reachable from `web`, but not from outside the VM, and
that's how a database or cache should be.

```quiz
In the shop's container, what does `localhost:5432` point to?
- [x] The shop's own container, where nothing listens on 5432
- [ ] The `db` service
- [ ] The VM
```

## Healthchecks and waiting

A container that **runs** isn't always **ready**: PostgreSQL needs a few seconds before it takes
connections, the shop about thirty. A `healthcheck` lets Docker know, and its state shows in
`docker compose ps` and `docker inspect`:

```run
docker inspect -f '{{.State.Health.Status}}' demo-cache-1
```

`depends_on` as a plain list waits only until the other container **started**. With
`condition: service_healthy` it waits until the healthcheck passes:

```run
cd ~/demo && docker compose config --format json | jq '.services.web.depends_on'
```

```quiz
The shop starts before PostgreSQL accepts connections and crashes. What fixes it?
- [x] A healthcheck on `db` and `depends_on: db: condition: service_healthy` on the shop
- [ ] `depends_on: [db]`
- [ ] `restart: "no"`
```

## Logs

`docker compose logs` shows every service's log; add a service name for one, and `-f` to follow
it live (Ctrl+C stops following, not the service):

```run
cd ~/demo && docker compose logs cache | tail -n 5
```

## Volumes and project names

Named volumes get the project name as a prefix, so two projects never share one by accident:

```run
docker volume ls
```

```run
docker inspect demo-cache-1 | jq '.[0].Mounts'
```

## Down

`docker compose down` stops and removes the containers and the network. Named volumes stay, so the
data survives the next `up`. `down -v` also removes the volumes, with their data:

```run
cd ~/demo && docker compose down
```

```run
docker volume ls
```

```run
cd ~/demo && docker compose down -v
```

```quiz
You want to restart the whole stack and keep the database. Which command is safe?
- [x] `docker compose down`, then `docker compose up -d`
- [ ] `docker compose down -v`, then `docker compose up -d`
- [ ] `docker volume prune`
```

## Clean up

```run
cd ~ && rm -rf ~/demo
```

Now open **Practice** and put the shop's stack together.
