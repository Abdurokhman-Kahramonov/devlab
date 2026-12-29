In the cloud, ordering something takes one command. Nobody sees it standing around afterwards, and it goes on costing. So a part of the work is to look after
what is there: what is it, who needs it, what does it cost?

Here you learn it in a small tea shop of its own, far away from Acme's things: in the region `eu-north-1` (Stockholm). So the real task stays untouched.

**There is no real cloud here.** An emulator in this VM plays AWS. There is no account, and there are no prices either: this tutorial counts with made-up ones.
Never type a real key into this VM.

Press **Run it** to try each command in the terminal. Stay in one terminal: it remembers some names for you.

## A server for the tea shop

One server, with a first disk of 10 GB and a second one of 50 GB for the pictures of the tea:

```run
aws ec2 run-instances --region eu-north-1 --image-id ami-devlab --instance-type t3.small --block-device-mappings 'DeviceName=/dev/xvda,Ebs={VolumeSize=10}' 'DeviceName=/dev/xvdb,Ebs={VolumeSize=50,DeleteOnTermination=false}' --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=tea-1},{Key=project,Value=tea}]' 'ResourceType=volume,Tags=[{Key=project,Value=tea}]' --query 'Instances[0].[InstanceId,InstanceType]' --output text
```

| Part | Meaning |
|---|---|
| `--region eu-north-1` | Where. Without it, everything happens in `us-east-1` |
| `--block-device-mappings` | The disks. `/dev/xvda` is the one that the server starts from |
| `DeleteOnTermination=false` | This disk stays when the server goes |
| `--tag-specifications` | Labels, for the server and for its disks |

The terminal keeps the server's ID under the name `TEA`:

```run
TEA=$(aws ec2 describe-instances --region eu-north-1 --filters Name=tag:Name,Values=tea-1 Name=instance-state-name,Values=pending,running --query 'Reservations[0].Instances[0].InstanceId' --output text); aws ec2 wait instance-running --region eu-north-1 --instance-ids $TEA; echo $TEA
```

At AWS, a disk is an **EBS volume**. It is a thing of its own, with its own ID and its own price:

```run
aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[].[VolumeId,Size,State,Attachments[0].InstanceId]' --output table
```

`in-use` means only: it is attached to a server. Whether anybody needs that server, AWS doesn't know.

What does this shop cost in a month? The price list of the tea shop (made up):

| What | Price for a month |
|---|---|
| Server `t3.small`, running | 20 |
| Disk | 1 for every 10 GB |
| Snapshot | 1 for every 20 GB |
| Elastic IP | 5 |

20 for the server, 1 for the first disk, 5 for the second one: 26.

## Asleep, and still on the bill

It is winter, nobody buys tea. Switch the server off:

```run
aws ec2 stop-instances --region eu-north-1 --instance-ids $TEA --query 'StoppingInstances[0].CurrentState.Name' --output text; aws ec2 wait instance-stopped --region eu-north-1 --instance-ids $TEA; aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[].[VolumeId,Size,State]' --output text
```

The server costs nothing now. But both disks are still there: something has to keep your data. So the shop that is switched off costs 6 every month.

```quiz
A stopped server has a disk of 500 GB. By the tea shop's list, what does it cost in a month?
- [ ] 0, because it is stopped
- [x] 50, for the disk
- [ ] 70, for the server and the disk
> Stopped means that no processor and no memory are kept for you. The disk is kept.
```

## An address that belongs to nobody

A server gets a new public address after each stop. If customers have to know the address, you order one that stays yours: an **Elastic IP**.

```run
aws ec2 allocate-address --region eu-north-1 --domain vpc --query '[AllocationId,PublicIp]' --output text
```

```run
IP=$(aws ec2 describe-addresses --region eu-north-1 --query 'Addresses[0].AllocationId' --output text); aws ec2 describe-addresses --region eu-north-1 --query 'Addresses[].[AllocationId,PublicIp,InstanceId]' --output text
```

`None` at the end: it is attached to no server. It costs all the same. At AWS every public IPv4 address costs, used or not, because there are too few of them in the world.

Attach it to the server, and look again:

```run
aws ec2 associate-address --region eu-north-1 --allocation-id $IP --instance-id $TEA --query AssociationId --output text; aws ec2 describe-addresses --region eu-north-1 --query 'Addresses[].[AllocationId,InstanceId]' --output text
```

## A copy, just to be safe

A **snapshot** is a copy of a disk at one moment. Make one of the big disk:

```run
DISK=$(aws ec2 describe-volumes --region eu-north-1 --filters Name=attachment.device,Values=/dev/xvdb --query 'Volumes[0].VolumeId' --output text); aws ec2 create-snapshot --region eu-north-1 --volume-id $DISK --description "Before I tidy up" --query '[SnapshotId,VolumeSize]' --output text
```

```run
aws ec2 describe-snapshots --region eu-north-1 --owner-ids self --query 'Snapshots[].[SnapshotId,VolumeSize,VolumeId,Description]' --output text
```

`--owner-ids self` means: only mine. At AWS there are also thousands of public ones from other people.

A snapshot is a good thing before you delete something. But somebody has to delete the snapshot, too, one day. It lives on also when its disk and its server have
long been gone. Then nobody finds it by chance any more.

## Terminate the server. Is everything gone?

Spring comes, and the shop moves out. The server isn't needed any more:

```run
aws ec2 terminate-instances --region eu-north-1 --instance-ids $TEA --query 'TerminatingInstances[0].CurrentState.Name' --output text; aws ec2 wait instance-terminated --region eu-north-1 --instance-ids $TEA; aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[].[VolumeId,Size,State]' --output text; aws ec2 describe-addresses --region eu-north-1 --query 'Addresses[].[AllocationId,InstanceId]' --output text; aws ec2 describe-snapshots --region eu-north-1 --owner-ids self --query 'Snapshots[].[SnapshotId,VolumeSize]' --output text
```

Three things have stayed behind, and each has its price:

- The first disk is gone with the server. **The second one isn't:** `available` means that it waits for a server.
- **The address** is attached to nobody again.
- **The snapshot** hasn't noticed anything.

This is how a bill grows: the server was the only thing that anybody thought of.

```quiz
You terminate a server that has one disk and an Elastic IP. There is also a snapshot of the disk. What goes on costing?
- [ ] Nothing, the server was all there was
- [ ] The disk and the snapshot
- [x] The Elastic IP and the snapshot
> The first disk normally goes with the server. A disk that you have added later normally doesn't. So look at the lists after each clean-up.
```

## Which region was it again?

You have started all this in Stockholm. Ask as you normally do:

```run
aws ec2 describe-volumes --filters Name=tag:project,Values=tea --query 'length(Volumes)'
```

0. Not because there is nothing, but because this command asks only in `us-east-1`. And in the web console it is the same: you see one region, and
the others are behind a small menu at the top.

`describe-regions` has the names of all regions. A loop asks in each of them (this takes about half a minute):

```run
for region in $(aws ec2 describe-regions --query 'Regions[].RegionName' --output text); do echo "$region $(aws ec2 describe-volumes --region $region --filters Name=tag:project,Values=tea --query 'length(Volumes)')"; done
```

There it is: `eu-north-1 1`.

`--filters Name=tag:project,Values=tea` finds only the tea shop's disks. When you look for forgotten things, leave the filter out: who forgets a thing has
mostly forgotten its label, too.

```quiz
Somebody says: "I have looked, we have no servers any more." What do you ask first?
- [x] In which regions?
- [ ] With which image?
- [ ] At what time?
> Each region is a world of its own. Empty lists come without a warning.
```

## Whose is it?

The disk that has stayed behind: who needs it? A **tag** answers that, if somebody has set it in time. Many companies have one rule: nothing without the tag `owner`.

```run
DISK=$(aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[0].VolumeId' --output text); aws ec2 create-tags --region eu-north-1 --resources $DISK --tags Key=owner,Value=lena; aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[].[VolumeId,Tags[?Key==`owner`]|[0].Value]' --output text
```

`create-tags` takes several IDs behind `--resources`: servers, disks, snapshots, addresses, but only of one region. A tag with the same key is overwritten, the others
stay.

And which disks have **no** owner? Make one without, and ask:

```run
aws ec2 create-volume --region eu-north-1 --availability-zone eu-north-1a --size 20 --query VolumeId --output text; aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[?length(Tags[?Key==`owner`] || `[]`)==`0`].[VolumeId,Size]' --output text
```

The key has to be exactly the same each time. `Owner` and `owner` are two different tags, and a list by `owner` doesn't find the other one:

```run
OTHER=$(aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[?Size==`20`].VolumeId' --output text); aws ec2 create-tags --region eu-north-1 --resources $OTHER --tags Key=Owner,Value=lena; aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[?length(Tags[?Key==`owner`] || `[]`)==`0`].[VolumeId,Size]' --output text
```

It is still in the list of those without an owner.

## A bucket is a little different

Buckets have tags, too, but another command, and one trap:

```run
aws s3api create-bucket --bucket tea-pictures --query Location --output text; aws s3api put-bucket-tagging --bucket tea-pictures --tagging 'TagSet=[{Key=project,Value=tea}]'; aws s3api put-bucket-tagging --bucket tea-pictures --tagging 'TagSet=[{Key=owner,Value=lena}]'; aws s3api get-bucket-tagging --bucket tea-pictures --query 'TagSet[].[Key,Value]' --output text
```

Where is `project`? `put-bucket-tagging` replaces **all** tags. So look first which ones are there, and write all of them. A bucket without any tag answers
`get-bucket-tagging` with an error, `NoSuchTagSet`.

And buckets are the exception with the regions: `aws s3 ls` shows those of all regions, whichever you ask.

## Clean up, with a list

Deleting has no way back. So the order is always the same: **list, look, delete, list again.**

```run
aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[].VolumeId' --output text; aws ec2 describe-addresses --region eu-north-1 --query 'Addresses[].AllocationId' --output text; aws ec2 describe-snapshots --region eu-north-1 --owner-ids self --query 'Snapshots[].SnapshotId' --output text
```

All of it is the tea shop's. Then away with it:

```run
for id in $(aws ec2 describe-volumes --region eu-north-1 --query 'Volumes[].VolumeId' --output text); do aws ec2 delete-volume --region eu-north-1 --volume-id $id; done; aws ec2 release-address --region eu-north-1 --allocation-id $IP; for id in $(aws ec2 describe-snapshots --region eu-north-1 --owner-ids self --query 'Snapshots[].SnapshotId' --output text); do aws ec2 delete-snapshot --region eu-north-1 --snapshot-id $id; done; aws s3 rb s3://tea-pictures
```

An address is *released*: you give it back, and somebody else may get it tomorrow. So nothing may point to it any more.

```run
aws ec2 describe-volumes --region eu-north-1 --query 'length(Volumes)'; aws ec2 describe-addresses --region eu-north-1 --query 'length(Addresses)'; aws ec2 describe-snapshots --region eu-north-1 --owner-ids self --query 'length(Snapshots)'
```

Three times 0. Such a loop deletes **everything** in a region. Here that was right. Where other people have things too, it is the quickest way into trouble.

```quiz
You find a disk of 400 GB that is attached to nothing. It has no name and no owner. What do you do at work?
- [ ] Delete it at once, it costs money
- [ ] Leave it, somebody will need it
- [x] Ask, wait some days, make a snapshot, and only then delete it
> A snapshot costs less than the disk, and it brings the data back if somebody comes after all. Give it an owner and a date.
```

## What is different in the real cloud

- **There you see the money:** *Billing → Cost Explorer* shows what each service has cost, about a day late. It can group by a tag, but only from the day on when you have switched
  that tag on (*Cost allocation tags*).
- **A budget alert** tells you before the end of the month. You name a sum, for example 5 dollars, and an address. When the sum is reached, or when AWS expects that it will be, a mail comes.
  It is only a mail: it stops nothing. The emulator has no costs, so there is nothing to try here.
- **Prices** differ by region and change. A disk is paid by its size, also when it is empty. A snapshot is paid only for what has changed since the one before.
- **An Elastic IP keeps its number there.** Here, a server's own address stands in its place while it is attached.
- **Terminating takes longer there,** some minutes. As long as a server is ending, its disks can't be deleted.
- **More things cost while they sleep:** a load balancer without servers, a NAT gateway, a database that is stopped (its disk costs, and after 7 days AWS starts it again by itself).

If you have an account of your own (you don't need one for this course): look today into *EC2 → Volumes*, *Snapshots* and *Elastic IPs*, in every region that you have ever used, or into *EC2 Global View*, which
shows all regions at once. Looking costs nothing.

Now switch to **Practice**: Nodira wants to know why the bill has doubled.
