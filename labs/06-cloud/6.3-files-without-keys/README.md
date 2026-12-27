# Files without keys

Salima, who sells tea to Acme, calls Nodira: "Why does Karim get more for a sack than I do?" She has found his contract **on the internet**. The bucket
with Acme's price lists is open to the whole world, and the contracts are in it, too.

Nodira looks closer and finds more. Somebody wanted to "save money" and has switched off the versions of the files. After that, the price list
of November was deleted, and the accounting needs it. And the price page gets its file with a key that stands in its start script: every server
has it, and everybody who may read the launch template.

> **There is no real cloud here.** An emulator inside this VM plays AWS: same commands, no account, no bill. **Never type a real key
> into this VM.**

| | |
|---|---|
| You | The user `builder`: may do everything with S3, EC2 and IAM. `aws` knows your key already |
| Bucket `acme-price-lists` | The price lists under `prices/`, the contracts under `contracts/` |
| Template `price-page` | A server from it shows `prices/2026-12.csv` on port 8080. In the evening the page is switched off, and every morning a new server is started from the template. Now it is evening: no server runs |
| `~/price-page/start.sh` | The script in this template (its user data), with the key |
| User `price-page` | The key belongs to this user, who may read the whole bucket |
| `s3get BUCKET/FILE` | A small program on every server here. It gets a file from S3 **with the role of the server** and prints it. Real programs do that with a library of AWS |

**S3** is the part of AWS for files, and a **bucket** is a place for them. **Versions** keep the old content when a file is changed or deleted. A **role** is a set of
rights without a key of its own: a server can have one, and gets keys from AWS that end after some hours. A **presigned link** opens one file for
everybody who has it, until its time is over.

## Your task
1. **Close the bucket** for everybody outside. And take care that nobody can open it again with a policy, also not by mistake.
2. **Bring back** `prices/2026-11.csv`, exactly as it was.
3. **Switch the versions on again.**
4. **A role instead of the key.** New servers from the template `price-page` read the price lists with a role. It may read everything under `prices/` and nothing
   else, and only servers can take it on. No key is in their user data any more. The page shows the same as before.
5. **Delete the old key.** Best at the end, when the page works without it.
6. **A link for Karim.** He needs `contracts/karim-2027.txt` tonight and has no user at Acme. Make a link that is good for 12 hours, and write it into the file `~/link.txt`.

Fixed are the names `acme-price-lists`, `price-page` (the template) and `~/link.txt`. What you call the role is up to you.

## Done when
**The bucket**
- Without a key, nobody can list, read, write or delete anything in it. (The files are still there: a bucket isn't closed because it is empty.) An old policy for everybody
  may only stay behind the block, where it counts for nothing for strangers. But for Acme's own users and roles it still counts, so better delete it.
- A policy that lets in everybody is refused, for this bucket or for the whole account.
- `prices/2026-11.csv` is back and has the same content as the original.
- When a file is written twice, both versions are there.

**The price page**
- A new server from the template `price-page` shows this month's price list on port 8080. The check starts one itself, and removes it. It gets the template's **default** version, as everybody who asks
  for none.
- This server has a role, and with it, it can read every price list under `prices/`, also a new one.
- The role can't do more: not read or list the contracts, not read anything else in the bucket, not write or delete a file anywhere, not read or change the bucket's policy, and
  not use IAM. (It may list `prices/`, if you like. The page doesn't need that.)
- Only servers can take on the role: its trust policy names the service `ec2.amazonaws.com` and nobody else. This line says "as written", because the emulator doesn't look at it.
- No key is in the user data of the template's default version. The ten newest other versions are looked at, too, because everybody who may read the template can read them. Only
  the old key may still stand in one of them: it is dead.
- The old key is refused, and the user `price-page` has no active key any more.

**The link**
- The link in `~/link.txt` opens Karim's contract, and no other file. It is signed with your own key, not with the root's.
- It is made for 12 hours at most, and is still good for 30 minutes when you check. If it has ended meanwhile, make a new one.

(The check takes **about a minute**. It writes some small files into the bucket, also with the role of the server, and starts a server. To see that AWS refuses at all, it also makes
a user and a bucket of its own. Everything has the name or the tag `devlab-check…`, and the check removes it, with all versions. When the block is on, it tries to put a policy for
everybody on your bucket. That has to be refused; if it isn't, the check puts your own policy back. It opens your link, but never prints it.)

## Try it like this
```bash
curl -i http://localhost:4566/acme-price-lists/contracts/karim-2027.txt      # without a key: like everybody in the world
aws ec2 run-instances --launch-template LaunchTemplateName=price-page        # like every morning
aws ec2 describe-instances --query 'Reservations[].Instances[].[InstanceId,PublicIpAddress,State.Name]' --output table
curl http://ADDRESS:8080                                                     # the price page
ssh ADDRESS s3get acme-price-lists/prices/2026-12.csv                        # with the role of this server
curl "$(cat ~/link.txt)"                                                     # like Karim
```

`terminate-instances` removes a server that you don't need any more.

## Commands you'll use
`aws s3api get-bucket-policy`, `delete-bucket-policy`, `put-public-access-block`, `list-object-versions`, `delete-object`, `put-bucket-versioning`,
`aws iam create-role`, `put-role-policy`, `create-instance-profile`, `add-role-to-instance-profile`, `list-access-keys`, `delete-access-key`,
`aws ec2 create-launch-template-version`, `modify-launch-template`, `run-instances`, `aws s3 presign`, `base64`, `curl`.

`aws s3api <command> help` explains each of them. Press `q` to leave the help.

## Good to know: what is different in the real cloud
- **Works here as there:** bucket policies and the block against public ones, versions and delete markers, links that end, and servers that get their keys from a role. The
  emulator really refuses, and the check tries it.
- **Only written down here: who may take on the role.** The emulator gives a server the keys of its role, whatever the trust policy says. On AWS, a role that doesn't let in
  `ec2.amazonaws.com` gives a server nothing. So the check reads this policy.
- **Not here: encryption, storage classes, copies in another region.** The tutorial says what they are for. On AWS, S3 encrypts every new file by itself.
- **A server without a role** has no keys at all on AWS. Here it has the root's keys in its environment, and could read everything. So the check looks at
  the page only when the server has a role.
- **Addresses:** on AWS the file is at `https://acme-price-lists.s3.us-east-1.amazonaws.com/prices/2026-12.csv`, with **https**. Here it is plain http, inside this VM.
- **The name of a bucket is unique in the whole world,** and robots try names all day. An open bucket is found.
- **Old versions cost money there.** But the answer isn't to switch them off. A **lifecycle rule** deletes old versions after some time, for example after 90 days.
- **On AWS, a new role needs some seconds** until a server can start with it. If it says "Invalid IAM Instance Profile", try again.
- **You may do everything with IAM here,** to keep the lab short. Whoever may do that can give himself all other rights, so at work only a few people have it.

What was public has been copied; always take that for sure. In real life, closing the bucket isn't the end: tell the people whose contracts were in it, and look into the logs who
has read them.
