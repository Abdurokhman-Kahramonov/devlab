You know AWS a little by now: buckets, users, roles, code that builds a network. Many companies use Google Cloud, and some use both. Good news: the ideas are the same. The names are different, and one thing is turned
around: where a right is written down.

Here you build a tiny tea shop on Google Cloud, with a bucket and a page of its own. The real task stays untouched.

**There is no real cloud here.** An emulator in this VM plays Google Cloud. There is no account and no bill. Never type a real key into this VM.

Press **Run it** to try each command in the terminal. Stay in one terminal: it remembers some names for you.

## The dictionary

On the left the name on AWS, on the right the one on Google Cloud:

| On AWS | On Google Cloud |
|---|---|
| Account | **Project** |
| S3 bucket | **Cloud Storage** bucket |
| Role, for a program | **Service account** |
| Policy, a list of what is allowed | **Role**, a ready-made list with a name |
| EC2 | Compute Engine |
| A container that AWS runs for you (ECS) | **Cloud Run** |

Watch out for the word **role**. On AWS a role is somebody: you take it on. On Google Cloud a role is a list of rights: you give it to somebody.

```quiz
A program on Google Cloud needs an identity of its own. What do you make for it?
- [ ] A role
- [x] A service account
- [ ] A project
> The service account is the "who". The role is the "what may it do".
```

## A project for everything

Everything on Google Cloud lies in a **project**: buckets, accounts, services, and the bill. A project's name is unique in the whole world, so there is often a random end:

```run
P=$(cat ~/practice/project); echo "$P"
```

The project is also a border. Whoever gets a right **in the project** has it for everything in there. Remember this sentence, you will see soon what it means.

## The code knows who you are

```run
cd ~/practice/tea && cat provider.tf
```

It is OpenTofu, as in lab 6.5, only with the provider `google`. New is the line `credentials`: a file with the key of the service account `deployer`. That is who you are here.

On your own computer you would log in with `gcloud auth application-default login` and have no key file at all. A key in a file is good for years, and it gets copied, sent around and forgotten. In this VM there is no Google to log in to.

## A bucket with a recipe

```run
cat main.tf
```

Two lines are worth a second look:

- `uniform_bucket_level_access = true`: only the rules of the bucket count. Without it every single file can have a list of its own, and nobody keeps track of that.
- `public_access_prevention = "enforced"`: Google refuses every rule that opens the bucket to everybody. (This emulator only writes it down. The real one means it.)

```run
tofu init -no-color | tail -n 3; tofu apply
```

Read the plan, type `yes`, and wait about 10 seconds. Now the recipe is in the cloud. Who may read it?

## Asking as somebody else

`deployer` may do everything, so its opinion is worth nothing. You need the view of the others. The small script `~/practice/ask` asks the cloud as anybody you like. First as a stranger:

```run
~/practice/ask stranger read $P-tea/recipe.txt
```

`403: refused`. A new bucket is closed, as on AWS.

How does the cloud know who is asking? With each request goes a **token**: a long random word that is good for one hour. A stranger has none. `ask` gets one for the account that you name, and sends it along.

In this emulator, everybody gets a token for every account. That makes trying easy, but it is **not** like that in reality: there, somebody has to give you the right to act for an account.

```quiz
You want to know whether a program can read a file. Whom do you ask as?
- [ ] As `deployer`, because it always works
- [x] As the program's own service account
- [ ] As a stranger
> Who may do everything never sees a missing right. Many "but it works for me" come from here.
```

## A guest who may read

Now an account for a program that reads the recipe:

```run
cp later/1-guest.tf . && cat 1-guest.tf
```

The second block is the heart of it. Read it as a sentence: **on this bucket**, `tea-guest` **has the role** "may look at objects". (An object is a file in a bucket.)

On AWS you would write a policy and hang it on the role. Here the rule hangs on the bucket. So to find out who may read a bucket, you look at the bucket.

```run
tofu apply -auto-approve -no-color | tail -n 3
```

```run
~/practice/ask tea-guest read $P-tea/recipe.txt; ~/practice/ask tea-guest write $P-tea/new.txt; ~/practice/ask tea-guest read $P-salaries/salaries.csv
```

It reads the recipe. It can't write, and the salaries of Acme are none of its business: two times `403`.

## The same rule, one floor too high

Somebody is in a hurry and gives the same role in the project instead of on the bucket:

```run
cp later/2-too-much.tf . && cat 2-too-much.tf
```

It looks harmless: the same account, the same role, "only read".

```run
tofu apply -auto-approve -no-color | tail -n 3; ~/practice/ask tea-guest read $P-salaries/salaries.csv
```

A name and a number: the tea guest reads the salaries. A right in the project counts for **every** bucket in it, also for those that somebody makes next year. And no rule of the salaries' bucket says so. Whoever looks only there sees nothing.

Take it back:

```run
rm 2-too-much.tf && tofu apply -auto-approve -no-color | tail -n 3; ~/practice/ask tea-guest read $P-salaries/salaries.csv
```

```quiz
An account has to read one bucket. Where does the rule belong?
- [x] On this bucket
- [ ] In the project, then it works everywhere
- [ ] In both places, to be safe
> As small as possible, and as close to the thing as possible. Then a stolen token opens one door and not the whole house.
```

Even worse, and very common: the role `roles/editor` in the project. It may change almost everything. In real projects many old programs still have it, because it was the comfortable way.

## A container without a server

Cloud Run takes a container image, starts it, and gives you an address. No server, no Docker, no nginx:

```run
cp later/3-counter.tf . && cat 3-counter.tf
```

- `image` is the image, as in Module 3.
- `env` sets an environment variable. The app says this word as its version.
- `service_account` is the account as which the app runs. In the real cloud the app gets this account's tokens by itself, so there is no key in the image and none in the code.

```run
tofu apply -auto-approve -no-color | tail -n 6
```

That needs about 10 to 20 seconds. Then:

```run
curl -s "$(tofu output -raw url)"
```

Each service gets a name of its own like this one. In the real cloud it ends with `run.app` and speaks HTTPS, without any work.

## Black tea, please

A new version is one word in the code:

```run
sed -i 's/green-tea/black-tea/' 3-counter.tf && tofu apply -auto-approve -no-color | tail -n 6; curl -s "$(tofu output -raw url)"
```

The address is the same, and the answer is new. Cloud Run calls each version a **revision**. It starts the new one, waits until it answers, and only then sends the visitors there.

```quiz
You write the wrong name for the image in the code. What happens to the visitors?
- [ ] They see an error until you repair it
- [x] They still get the old revision, because the new one never answers
- [ ] The service is deleted
> The new revision gets visitors only when it runs. The mistake is still there, but nobody outside notices it.
```

## A door for everybody (only to read)

In the real cloud, a new Cloud Run service lets **nobody** in. A page for the whole world needs one more rule:

```
resource "google_cloud_run_v2_service_iam_member" "public" {
  name     = google_cloud_run_v2_service.counter.name
  location = "europe-west1"
  role     = "roles/run.invoker"
  member   = "allUsers"
}
```

`allUsers` is everybody in the world. On a web page that is right: everybody may **call** it. On a bucket with prices it would be a data leak. The word is the same, the place decides.

This emulator lets everybody in with or without this rule.

## What is different in the real cloud

- Without a token you can do nothing at all there. Here a stranger is stopped only at buckets. With everything else, the emulator lets him do what he wants.
- Cloud Run stops the container when nobody comes, and then you pay nothing. The first visitor after that waits a moment. When many come, it starts more.
- You can send 10 % of the visitors to a new revision and look before you send all.
- Each service of Google has to be switched on once in a project ("enable the API"). OpenTofu can do it with `google_project_service`.
- Buckets cost money for each gigabyte, and for what is downloaded.

You have a Google account of your own and want to see it there? Do that on your own computer, not in this VM: no real key belongs in here. Set up a budget alert first, and run `tofu destroy` on the same evening. DevLab never asks you for that, and it never checks it.

## Tidy up

Read what it wants to delete, then type `yes`:

```run
tofu destroy
```

```run
tofu state list; ~/practice/ask stranger read $P-tea/recipe.txt
```

The list is empty, and the bucket is gone: `404`.

Now switch to **Practice**: a customer waits for his price list. One account may read it, and nobody else.
