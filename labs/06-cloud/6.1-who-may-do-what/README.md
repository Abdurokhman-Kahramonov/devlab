# Who may do what

Acme has moved into the cloud, and it was quick: one account, one key, and everybody uses it. It is the **root key**, and it may
do everything: read the salaries, delete the shop, give away new keys. Last week a key of the old build server, `ci-old`,
was found in a public repository. Nodira wants an end to this before the first bill comes.

Give the people who read the monthly reports only that. Let them bring out a new release only in a role that they take on
with a second factor. And take the old key away.

> **There is no real cloud here.** An emulator inside this VM plays AWS: same commands, same answers, no account, no
> bill. **Never type a real key into this VM.**

| | |
|---|---|
| Your first key | The profile `root` in `~/.aws`: `aws --profile root iam list-users` |
| Bucket `reports` | The monthly reports, under `monthly/` |
| Bucket `releases` | New versions of the shop, under `shop/` |
| Bucket `salaries` | Nobody's business |
| User `ci-old` | The old build server. It is gone, its user isn't. `~/leak/found-in-public.env` is what somebody has found |
| Number of the account | `000000000000` |

**IAM** is the part of AWS that decides who may do what. A **bucket** is a place for files in **S3**. A **policy** is a small JSON text with rights.
A **role** is a set of rights that somebody takes on for a while. **MFA** is a second factor: besides the key, a code that changes every 30
seconds.

## Your task
1. **A group `readers`** that may list and read the reports in the bucket `reports`, and nothing else.
2. **A user `reader`** in this group, with a key of its own in your profile `reader`.
3. **A second factor for `reader`.** In real life its secret (the **seed**) is in a phone. Here it is in the file `~/.aws/mfa-seed`,
   which only you can read, and `oathtool` shows the codes.
4. **A role `deployer`** that may put files under `shop/` into the bucket `releases`. Only the user `reader` can take it on, and only with a code. Your
   profile `deployer` takes it on.
5. **The end of `ci-old`:** no key of this user works any more, and nobody has all rights any more.

Fixed are the names `readers`, `reader`, `deployer` (the role and the profile), and `~/.aws/mfa-seed`. How you write the policies, and what you
call them and the MFA device, is up to you.

## Done when
**The user**
- The profile `reader` has the keys of the user `reader`, and this user is in the group `readers`.
- `reader` can list and read what is under `monthly/` in `reports`,
- but can't write or delete there,
- can't look into `salaries`,
- can neither read nor write in `releases` without the role,
- and can't change any rights (IAM): make no users, and give nobody a policy.
- The rights come from the group: another user in `readers` can list and read the reports, too.

**The role**
- `reader` has a second factor. The seed in `~/.aws/mfa-seed` is the right one, and only you can read the file. The profile `deployer` names the
  role, the profile `reader` and the MFA device.
- Without a code, `reader` can't take on `deployer`.
- With a code, `deployer` can put files under `shop/` into `releases`,
- but can put them nowhere else: not outside `shop/`, and not into another bucket. It can't look into `salaries` or change rights either.
- No other user can take on `deployer`, also not one with a second factor and the right to take on every role. The role's trust policy names
  the user `reader` and nobody else.

**The old things**
- The leaked key is refused.
- `ci-old` has no active key at all, or is gone.
- No user may do everything (`Action: *` on `Resource: *`), neither directly nor through a group. The check looks only for this. Rights such as
  `iam:*` are nearly as much: whoever has them can give himself all the others.

(The check takes **a little more than a minute**. If you have just used a code, it waits up to 30 seconds for the next one, because a code
works only once. It makes some users, a role, a bucket, an MFA device and some small files of its own, all called `devlab-check-…`, and removes them. One of
its users is in your group `readers` for a moment. It uses the keys you made in this lab, from `~/.aws`, but it never prints them.)

## Commands you'll use
`aws iam create-group`, `create-user`, `add-user-to-group`, `put-group-policy`, `create-access-key`, `create-role`, `put-role-policy`,
`create-virtual-mfa-device`, `enable-mfa-device`, `list-access-keys`, `update-access-key`, `delete-access-key`,
`detach-user-policy`, `aws configure --profile …`, `aws sts get-caller-identity`, `aws s3 ls`, `aws s3 cp`, `oathtool`.

`aws iam <command> help` explains each of them. Press `q` to leave the help.

## Good to know: what is different in the real cloud
- **Works here as there:** users, groups, roles, policies, keys, and the second factor. The emulator really refuses, and the check tries it.
- **Nobody warns you here about a wrong action name.** On AWS, the web console does. With `aws iam put-…-policy` you have to ask there, too:
  `aws accessanalyzer validate-policy`. So type names carefully.
- **On AWS, a change needs some seconds** until it works everywhere. Here it works at once.
- **The root user should have no key there.** It has a password and a second factor, and you lock it away on the first day. People get their rights
  from one central place (**IAM Identity Center**), with keys that end after some hours. Users with keys that never end, as in this lab, are the
  old way; you will still meet it everywhere.
- **The name of a bucket is unique in the whole world.** `reports` was taken long ago.
- **Never put the seed beside the key,** as here. Then it is no second factor: who steals the folder has both.
- **Not here: the bill.** The emulator has no costs. The tutorial tells you what to switch on first in an account of your own.

If a key of yours gets into a commit in real life: first switch it off, then look for what was done with it, and only then clean up
the commit. Robots find such keys within minutes. Switching it off isn't all: whoever had the key may have made temporary keys with it. They live
on until they expire, so also take away the user's rights, and look for new users and keys.
