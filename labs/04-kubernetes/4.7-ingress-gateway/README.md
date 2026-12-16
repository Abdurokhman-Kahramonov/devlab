# Let the world in

Three apps of Acme Tea Co. run in the cluster, each with a Service: the **shop**, the greeting app
**hello** (version 1.0) and its new version **hello-next** (1.1). But their Services only have
addresses *inside* the cluster. Customers can't reach any of them.

In lab 2.4, nginx sent requests to the right app by host name. In this cluster, **Traefik** does
that job. It already listens on port **80** of the VM, and it can be told what to do in two ways:
- with an **Ingress**, the classic way that you will find in most clusters;
- with the **Gateway API** (an `HTTPRoute`), the newer way that can do more, such as splitting
  traffic between two versions.

You will use each once. Names like `shop.lab.internal` aren't in any DNS, so test with curl's `-H`:
`curl -H 'Host: shop.lab.internal' http://127.0.0.1/`.

## Your task
In the namespace `default`, best from files in `~/k8s/`:

1. An **Ingress** named **`shop`** (class `traefik`): all requests for the host
   **`shop.lab.internal`**, whatever the path, go to the Service `shop`, port 80.
2. An **HTTPRoute** named **`hello`** for the host **`hello.lab.internal`** and all its
   paths, attached to the Gateway **`traefik-gateway`** in the namespace **`kube-system`**:
   - **90 %** of the requests go to the Service `hello`, **10 %** to `hello-next` (both port 80), so
     a few customers try the new version first;
   - requests with the header **`X-Canary: true`** always go to `hello-next`, for the testers.

## Done when
All through port 80 of the VM's address:
- `shop.lab.internal` answers from the shop, also on other paths such as `/api/products`.
- `hello.lab.internal` answers on every path, also `/health`: from `hello`, and about every tenth time from `hello-next`
  (the check sends 200 requests and accepts 4 to 20 %).
- With the header `X-Canary: true`, every answer comes from `hello-next`. Other values, such as
  `X-Canary: false`, get no special treatment.
- Any other host name gets `404`.
- The Ingress has the class `traefik`; the Gateway has accepted the HTTPRoute.

## Commands you'll use
`kubectl get services,gateways -A`, `kubectl create ingress … --dry-run=client -o yaml`, `nano`,
`kubectl explain httproute.spec.rules`, `kubectl apply -f`, `kubectl describe httproute`,
`curl -H 'Host: …'`.
