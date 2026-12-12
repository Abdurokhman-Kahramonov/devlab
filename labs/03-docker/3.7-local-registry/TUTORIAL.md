Every `docker pull` so far came from a **registry**, a server that stores images and hands them
out over HTTP. In this lesson you run a practice registry on port 5001, push a tiny image to it
and read what it stores through its HTTP API. The shop and the real registry on port 5000 are
your task afterwards.

Press **Run it** to try each command in the terminal on the right.

## A registry in a container

The open source registry is itself an image, `registry:3`. It has no password, so publish its
port on `127.0.0.1` only: then nothing outside this VM can reach it:

```run
docker run -d --name practice-registry -p 127.0.0.1:5001:5000 registry:3
```

```run
docker port practice-registry
```

The API lives under `/v2/`. `_catalog` lists the repositories; there are none yet:

```run
curl -s http://127.0.0.1:5001/v2/_catalog
```

```quiz
Why publish the registry with `-p 127.0.0.1:5001:5000` and not `-p 5001:5000`?
- [x] It has no authentication: on every address, anyone who reaches the VM could push and pull
- [ ] Docker refuses to push to any other address
- [ ] It makes pushes faster
```

## Push

Build a tiny image to push:

```run
mkdir -p ~/tiny && printf 'FROM alpine:3.25\nRUN echo "hello from tiny" > /hello.txt\n' > ~/tiny/Dockerfile
```

```run
docker build -q -t tiny:1 ~/tiny
```

The image's **name** says where it goes: a name that starts with a host and port is pushed to
that registry. Give the image a second name with `docker tag` (no copy, the same image ID), then
push:

```run
docker tag tiny:1 localhost:5001/tiny:1
```

```run
docker push localhost:5001/tiny:1
```

```run
curl -s http://127.0.0.1:5001/v2/_catalog
```

```run
curl -s http://127.0.0.1:5001/v2/tiny/tags/list
```

The `alpine` layers were pushed too: a registry needs every layer of an image, not only the new
ones.

## Index, manifest, layers

What the registry stores for a tag is a small JSON document. It only sends a format you say you
accept, with an `Accept` header. Ask for an **index**:

```run
curl -s -H 'Accept: application/vnd.oci.image.index.v1+json' http://127.0.0.1:5001/v2/tiny/manifests/1 > ~/tiny/index.json
```

```run
jq '.manifests[] | {digest, platform}' ~/tiny/index.json
```

An index has one entry per platform. `docker build` also adds an **attestation** entry
(`unknown/unknown`): a record of how the image was built, not something you can run.

The digest the registry gives for the tag is the image ID Docker shows locally. Same digest,
same image:

```run
curl -sI -H 'Accept: application/vnd.oci.image.index.v1+json' http://127.0.0.1:5001/v2/tiny/manifests/1 | grep -i docker-content-digest
```

```run
docker image inspect -f '{{.Id}}' tiny:1
```

Follow the `linux` entry to its **manifest**: the image config plus a list of layers:

```run
curl -s -H 'Accept: application/vnd.oci.image.manifest.v1+json' http://127.0.0.1:5001/v2/tiny/manifests/$(jq -r '.manifests[] | select(.platform.os == "linux") | .digest' ~/tiny/index.json) > ~/tiny/manifest.json
```

```run
jq '.layers' ~/tiny/manifest.json
```

```quiz
An index lists `linux/amd64`, `linux/arm64` and `unknown/unknown`. Which entry does a server with an Intel CPU pull?
- [x] `linux/amd64`
- [ ] `unknown/unknown`
- [ ] All three
```

## Compressed and unpacked digests

Each layer is a compressed tar archive, and the registry names it by the digest of the
compressed bytes. `docker inspect` shows other digests for the same layers: **diff IDs**, the
digests of the unpacked archives:

```run
docker image inspect tiny:1 | jq '.[0].RootFS.Layers'
```

Download the last layer from the registry and list it, like any `.tar.gz`:

```run
curl -s http://127.0.0.1:5001/v2/tiny/blobs/$(jq -r '.layers[-1].digest' ~/tiny/manifest.json) | tar -tz
```

That layer holds only what the `RUN echo` step added.

```quiz
You need the digest of a layer as the registry stores it. Where do you read it?
- [x] In the manifest's `layers` list
- [ ] In `docker inspect`'s `RootFS.Layers`
- [ ] In `docker history`
```

## Pull it back

Remove the local name and pull it from the registry:

```run
docker image rm localhost:5001/tiny:1
```

```run
docker pull localhost:5001/tiny:1
```

```run
docker image ls --digests | grep tiny
```

## Clean up

```run
docker rm -f -v practice-registry
```

```run
docker image rm tiny:1 localhost:5001/tiny:1
```

```run
rm -rf ~/tiny
```

Now open **Practice** and push the shop to a registry of its own.
