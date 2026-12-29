# The bill

Acme's bill for the cloud has doubled, and the number of customers hasn't. Timur, who set up most of it, says: "I only tried some things.
I'm sure I have switched everything off." Nodira has written down what Acme really needs. Everything else has to go. But first
she wants to know what it has cost.

> **There is no real cloud here.** An emulator inside this VM plays AWS: same commands, no account, **no bill**. It has no prices of its own, so this
> lab gives you a made-up price list. **Never type a real key into this VM.**

| | |
|---|---|
| You | The user `builder`: may do everything with EC2 and S3. `aws` knows your key already |
| `~/inventory.md` | What Acme needs, and who owns it. It is complete |
| `~/bill/prices.md` | The price list: round numbers, for one month |
| `~/bill/answer.txt` | Your two answers go here |

A **disk** is called *EBS volume* at AWS. A server has at least one, and a disk can also exist without a server. A **snapshot** is a copy of a disk at one moment.
An **Elastic IP** is a public address that you keep until you give it back. A **region** is one place in the world with data
centers of its own, and most commands show only one region: yours is `us-east-1`. A **tag** is a label on a thing: a key and a value.

## What is in use, and what isn't?
- **In use** is what `~/inventory.md` names, and everything that is attached to a server from there.
- **Unused is all the rest:** also a server that runs, if the inventory doesn't know it, and also what is attached to such a server.
- It doesn't matter whether a server runs. One in the inventory is stopped on purpose.

## Your task
1. **Find everything that nobody uses:** servers, disks, addresses and snapshots. Acme has things in more than one region, and nobody has written down in which.
2. **Write down two answers** in `~/bill/answer.txt`, *before* you stop or delete anything. What counts is how everything was at the start:
   - the ID of the unused thing that costs most (each server and each disk counts for itself),
   - what all unused things cost together in one month.
3. **Delete everything that nobody uses,** and nothing else.
4. **Give the rest an owner:** every server, every disk and every bucket gets the tag `owner`. Its value is the name in the column *Owner* of the inventory. A disk has the
   owner of its server.

> **What is deleted here is gone,** as in the real cloud: no question, no trash can. So make a list first, and look twice.

## Done when
**The answers**
- `most expensive:` has the right ID, and `sum:` the right number, by the price list and as everything was at the start. (Your own list belongs in another file.)

**What is gone**
- In `us-east-1`, nothing unused is left: no server, no disk, no address, no snapshot.
- The same in every other region.

**What is still there**
- Everything in use is still there, with the same IDs: servers, disks, the address, the snapshot `keep-until-audit` and the buckets, with what is in them. The disks and the address are attached to their servers,
  and `shop` and `reports` run.
- Every server and every disk that is left has the tag `owner` with the right name.
- Every bucket has it, too.

(The check takes **about 10 seconds**, and up to half a minute more just after this VM has started. It only reads, and changes nothing. Servers, disks and buckets that you make yourself here need the tag `owner`, too, with any name. The
tutorial's tea shop is in another region, and the check doesn't look there. It doesn't look at addresses and snapshots that you make yourself, either:
those are yours to tidy up.)

## Try it like this
```bash
aws ec2 describe-volumes --query 'Volumes[].[VolumeId,Size,State,Attachments[0].InstanceId]' --output table
aws ec2 describe-volumes --region REGION --query 'length(Volumes)'        # the same question in another region
aws ec2 describe-tags --filters Name=key,Values=owner --output table       # who has an owner already
```

## Commands you'll use
`aws ec2 describe-regions`, `describe-instances`, `describe-volumes`, `describe-addresses`, `describe-snapshots --owner-ids self`,
`terminate-instances`, `delete-volume`, `release-address`, `delete-snapshot`, `create-tags`; `aws s3 ls`, `aws s3api put-bucket-tagging`,
`get-bucket-tagging`.

`aws ec2 <command> help` explains each of them. Press `q` to leave the help.

## Good to know: what is different in the real cloud
- **Works here as there:** servers, disks, addresses and snapshots in regions that know nothing of each other; what stays behind when a server goes; tags.
- **Not here: the bill itself.** At AWS you see it under *Billing → Cost Explorer*, about a day late. It can group the costs by a tag, but only by one that you have
  switched on there before (a *cost allocation tag*). That is what owner tags are good for.
- **The prices are made up.** Real ones have many digits, differ from region to region, and change. A server is paid by the second. A snapshot costs only
  for the blocks that have changed since the one before.
- **Every public IPv4 address costs there,** also the one that a running server gets by itself. Here only Elastic IPs count.
- **Disks are only written down here.** You can make them, attach them and delete them, but a server here doesn't see a second disk.
- **An Elastic IP stays the same there,** that is what it is for. Here it shows the server's own address as long as it is attached. Its ID (`eipalloc-…`) stays the same.
- **All dates here are of today,** because the lab has just been made. In a real account, *how old* and *when used last* are good questions, too.
- **`describe-snapshots` can't filter by tags here:** with `--filters Name=tag:…` the emulator shows all snapshots. Use `--query`, or read the whole list.
- **An image belongs to one region there.** `ami-devlab` is in every region here.
- **There can be a trash can there:** the *Recycle Bin* keeps deleted snapshots and disks for some days, but only if somebody has switched it on before.
- **At work, ask first.** Stop a server for a week before you terminate it, and make a snapshot of a disk before you delete it. Somebody
  may need it, and hasn't told anybody.
