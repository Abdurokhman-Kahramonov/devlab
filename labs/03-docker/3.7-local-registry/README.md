# Push to your own registry

Images reach servers through a **registry**: `docker push` uploads one, `docker pull` downloads
it. Before using a hosted one, the team wants to see how a registry works inside: run the open
source registry on this VM, push the shop to it, and read what it stores. `shop:1.0` is already
built, and the image `registry:3` is on the VM.

## Your task
1. Run `registry:3` as a container named `registry`: port 5000 published on **127.0.0.1 only**
   (it has no password), the named volume `registry-data` at `/var/lib/registry`, restart policy
   `unless-stopped` (`always` also passes).
2. Tag `shop:1.0` as `localhost:5000/shop:1.0` and push it.
3. Delete the local `localhost:5000/shop:1.0` tag and pull it back from the registry.
4. Read the image's manifest from the registry's HTTP API with `curl`, follow it to this VM's
   platform (`linux/amd64`, or `arm64` on Apple silicon) and write `~/answers/layers.txt`:

   ```
   layers=<number of layers>
   jar-layer=sha256:<digest of the layer that holds shop.jar, as the registry lists it>
   ```

## Done when
- `registry` runs from `registry:3`, publishes 5000 on `127.0.0.1` only, keeps its data in
  `registry-data` at `/var/lib/registry`, restarts `unless-stopped`.
- The registry lists `shop` with the tag `1.0` (`/v2/_catalog`, `/v2/shop/tags/list`).
- The digest the registry gives for `shop:1.0` is the local image ID of `shop:1.0` (don't rebuild
  it after the push).
- `localhost:5000/shop:1.0` exists locally again, with the same digest.
- `layers=` and `jar-layer=` match the manifest. The check downloads the layers itself to find
  `shop.jar`.

## Commands you'll use
`docker run`, `docker tag`, `docker push`, `docker image rm`, `docker pull`, `curl -H 'Accept: …'`,
`jq`, `tar -tz`.
