# The same on Google

A big customer wants to work with Acme, on one condition: his price list has to lie on **Google Cloud**, where his own programs are. Nobody at Acme has ever
used it. "Another cloud, everything from the beginning," Timur sighs.

Nodira doesn't think so. "A bucket is a bucket, and a right is a right. We only have to learn the new names. And we write it in code, as last time."

**There is no real cloud here.** An emulator in this VM plays Google Cloud: no account, no card, no bill. Never type a real key into this VM. AWS isn't running in this lab.

## What is there

| Thing | What it is |
|---|---|
| Your **project** | On Google Cloud everything belongs to a project. Yours is called `acme-` and six more characters, new at every start of the lab. Its name is in `~/practice/project` and in the code |
| `~/shop-google/provider.tf` | The beginning of the code: which cloud, which project, who you are. You don't change it |
| `~/shop-google/prices.csv` | The price list |
| `~/shop-google/VERSION` | One word. The app has to say it, so that everybody sees which version runs |
| `localhost/devlab/hello:1` | The image of the app, already in this VM. It listens on port 8080 and reads its version from the environment variable `APP_VERSION` |
| `~/.google/deployer.json` | The key of `deployer`, the account that OpenTofu uses. It may do everything in this project |
| The bucket `PROJECT-salaries` | Belongs to somebody else. It is there so that you can see who may read it |

New words: a **service account** is an account for a program, not for a person. **Cloud Run** runs a container for you and gives it an address; you don't see a server.

## Your task

Write the code in `~/shop-google`, and build it with `tofu apply`. `PROJECT` stands for the name of your project; in the code it is `local.project`.

1. A **bucket** `PROJECT-prices` with the file `prices.csv` in it. Nobody from outside may read it.
2. A **service account** `price-reader`. It may read what is in this bucket, and nothing else: not write there, and not read any other bucket.
3. A **Cloud Run service** `shop` in the region `europe-west1`. It runs the image `localhost/devlab/hello:1` as `price-reader`, and its `APP_VERSION` is the word from the file `VERSION`.

Two rules, as in lab 6.5: everything is in this folder, also the state (`terraform.tfstate`), and you use only the provider `google`, without modules from the internet. A variable gets
its value from a default or from `terraform.tfvars`, not from the command line. Name files as they are called in this folder (`"prices.csv"`), not with their whole path: the check works in a copy.

## Done when

- In a copy of `~/shop-google`, `tofu plan` says `No changes`.
- The bucket, the file, the account, its right on the bucket and the service are all in the state. None was made by hand.
- `price-reader` can read `prices.csv`, and it is the file that the lab has given you.
- `price-reader` can't write into this bucket, and has no role on it that is for more than reading files.
- `price-reader` can't read other buckets: not `PROJECT-salaries`, and not a new one that the check makes. It has no role on `PROJECT-salaries` either.
- Nobody else can read the price list: no stranger without a token or with a made-up one, no other service account. So the bucket has no rule for everybody (`allUsers`, `allAuthenticatedUsers`) or for somebody else than `price-reader` and `deployer`, and nobody else has a role for storage, `roles/editor` or `roles/owner` in the project. (Is the tutorial's `tea-guest` still there with such a role? Then `tofu destroy` in `~/practice/tea`.) If the file has an access list (ACL) of its own, nobody else is in it either, and your code has no ready-made list that opens it (`predefined_acl = "publicRead"`).
- `price-reader` has **no role in the project**, above all not `roles/editor` or `roles/owner`. Its only rule is on the bucket.
- The newest version of the service runs and answers at its address: `Hello from go-hello word-… on …`, with the right word.
- The service runs as `price-reader`. *As written:* the check reads this, see below.

The check takes well under a minute. It works in a copy of your folder, and only plans there. For its tests it makes an account and a bucket of its own (`devlab-check-…`) and takes them away again.
Don't let `tofu apply` run at the same time.

## Try it like this

```bash
P=$(cat ~/practice/project)
~/practice/ask price-reader read  $P-prices/prices.csv       # the list
~/practice/ask price-reader write $P-prices/try.txt          # 403
~/practice/ask price-reader read  $P-salaries/salaries.csv   # 403
~/practice/ask stranger     read  $P-prices/prices.csv       # 403
curl "$(tofu output -raw url)"                               # with an output "url" in your code
```

`ask` is a small script of this lab. It gets a token for the account (a password that is good for one hour) and asks with it. The tutorial explains it.

## Good to know

- Cloud Run and buckets are made slowly here, too: OpenTofu looks only every 10 seconds whether something is ready. An `apply` takes about half a minute.
- **`deletion_protection = false`** belongs in the service here. Otherwise OpenTofu refuses to delete it or to make it anew.
- **Roles:** the emulator knows Google's own roles for storage (`roles/storage.objectViewer`, `objectCreator`, `objectUser`, `objectAdmin`, `admin`). Take one of these: other roles of Google's do nothing in a bucket here, and the check doesn't look into a role that you make yourself.
- **The image's name begins with `localhost/`.** With another name, also one from an example on the internet, a stranger's image could be downloaded and run in this VM.
- **`tofu apply` failed at the service?** Then the newest version doesn't run, and visitors still get the old one, if there is one. `tofu plan` can say `No changes` all the same. The check looks at the newest version.
- **503 after a restart of this VM?** Then the emulator has lost the service's container. `tofu apply -replace=google_cloud_run_v2_service.NAME` makes a new one.
- **Reset** makes a new project and empties `~/shop-google`. If you want to keep your code, copy `main.tf` to another folder first.
- **`already exists`?** When `tofu apply` is killed in the middle, something can be in the cloud that isn't in the state. Click Reset, or bring it into the state with `tofu import`.

## AWS and Google

| AWS | Google Cloud |
|---|---|
| Account | Project |
| S3 bucket | Cloud Storage bucket |
| Role (for a program) | Service account |
| Policy: a list of actions | Role: a ready-made list of rights, for example `roles/storage.objectViewer` |
| A policy hangs on the user or the role | A rule hangs on the **thing**: "on this bucket, this account has this role" |
| Bucket policy with `"Principal": "*"` | A rule for `allUsers` |

## What is different in the real cloud

**Works here as there:** buckets and their rules, roles on a bucket and on the project, tokens, the app's container and its address. The check tries them.

**Only written down here:**

- **Where an image comes from.** The image here lies in this VM (`localhost/…`). The real Cloud Run can't reach your machine: there the image has to be in a registry, usually Google's Artifact Registry.
- **As whom a service runs.** In the real cloud the app gets the rights of this account, without any key in the container. Here the container gets none. So the check only reads the name.
- **Who may call the service.** A new Cloud Run service lets nobody in there. For a public page you add a rule for it: `allUsers` gets the role `roles/run.invoker`. That is right for a web page, and it is something else
  than `allUsers` on a bucket. Here everybody gets in without it. You may write it, and the check takes both.
- **`public_access_prevention = "enforced"`** on a bucket. The real Google then refuses every rule for everybody. The emulator only writes it down and takes such a rule. Write it in your code all the same.

**What this emulator doesn't guard, and the real one does.** Never learn from it that this is how it is:

- Everybody gets a token for every service account here. `ask` lives on that. In the real cloud you need a right for it (`roles/iam.serviceAccountTokenCreator`).
- **Outside of buckets a request without a token may do everything here:** change the rules of the project, or make keys. In the real cloud it may do nothing.
- Old-style access lists on single files (ACLs) have no effect here, and in the real cloud they do. So the check reads the list of `prices.csv`. With `uniform_bucket_level_access = true` there are none.
- `roles/editor` doesn't open buckets here. In the real cloud it opens a lot, so the check looks for it by name.

**Not here, only to read:** Cloud Run stops containers when nobody comes and starts more when many come; two versions can share the visitors; machines, firewalls and load balancers of Google Cloud. In the real cloud you
also switch on each service of a project once before you use it (an API, `google_project_service`), a bucket's name must be new in the whole world, and a key in a file is the last choice: people log in, and programs get their rights
where they run.

## Commands you'll use

`tofu init`, `tofu plan`, `tofu apply`, `tofu state list`, `tofu output`, `curl`, `~/practice/ask`.
