In lab 6.2, nothing on the server's disk was worth keeping. But a shop has files that must not get lost, and that not everybody may see: price lists, contracts, pictures. In
the cloud they aren't on a server, but in **S3**, a service that does nothing but keep files.

Here you learn it in a small tea shop of its own, so the real task stays untouched. You will open a bucket to the whole world and close it again, delete a file and bring it back, give
a server a role, and hand out a file by a link that ends.

**There is no real cloud here.** An emulator in this VM plays AWS. There is no account and no bill. Never type a real key into this VM.

Press **Run it** to try each command in the terminal. Stay in one terminal: it remembers some names for you.

## A bucket isn't a folder

A **bucket** is a place for files. The tea shop gets one, with a menu for the guests and a recipe that nobody should see:

```run
aws s3 mb s3://tea-menu && echo "green tea: 3" | aws s3 cp - s3://tea-menu/today/menu.txt && echo "a pinch of cardamom" | aws s3 cp - s3://tea-menu/secret/chai.txt
```

```run
aws s3 ls s3://tea-menu
```

That looks like two folders. (`PRE` means *prefix*: the beginning of a name.) But now ask for what is really there:

```run
aws s3api list-objects-v2 --bucket tea-menu --query 'Contents[].[Key,Size]' --output text
```

Two files, each with one long name, its **key**. The slash is only a character in it. `aws s3 ls` makes folders of that, for your eyes. This has consequences:

- There are no empty folders, and you can't rename one: every file under it gets a new name, one by one.
- You can't change a file a little. You always upload all of it.
- Rights go by the beginning of the name: `arn:aws:s3:::tea-menu/today/*` is everything that starts with `today/`.

```quiz
A role may read `arn:aws:s3:::tea-menu/today`. Can it read `today/menu.txt`?
- [ ] Yes, it is in this folder
- [x] No, this is only the name of one file, called "today"
- [ ] Yes, but not the other files
> There is no folder. Without `/*` at the end, the resource is exactly one name.
```

## Every file has an address

Every file in S3 can be reached with a browser, if somebody lets you:

```run
curl -s -w '\nstatus: %{http_code}\n' http://localhost:4566/tea-menu/today/menu.txt
```

`AccessDenied`, status 403. `aws` signs each request with your key. `curl` has no key, so here you are a **stranger**, like everybody in the world. And a
new bucket is closed for strangers.

## Four ways to open a bucket to the world

Again and again a company is in the news because its bucket was open. It doesn't happen by itself. There are four ways:

| Way | What it is |
|---|---|
| A bucket policy for everybody | A policy on the bucket itself, with `"Principal": "*"`. The usual one |
| An ACL on the bucket | An old list of rights. New buckets have ACLs switched off |
| An ACL on one file | The same list, but on a single file, where nobody looks for it |
| An access point | A second door to the bucket, with a policy of its own. It opens only what the bucket's own policy passes on to it. (Not here) |

In lab 6.1 a policy was on a user or a role: what may **he** do? A **bucket policy** is on the other side: who may do something with **me**? So it has a `Principal`, and `*` is everybody:

```run
cat ~/practice/tea-public.json
```

Guests should see the menu, so somebody tries this:

```run
aws s3api put-bucket-policy --bucket tea-menu --policy file://$HOME/practice/tea-public.json
```

Refused, although you may do everything with S3. This is **Block Public Access**, a safety switch that every new bucket has:

```run
aws s3api get-public-access-block --bucket tea-menu
```

| Setting | What it does |
|---|---|
| `BlockPublicPolicy` | Refuses a **new** policy for everybody |
| `RestrictPublicBuckets` | A policy for everybody that is **already there** doesn't count for strangers |
| `BlockPublicAcls` | Refuses a new ACL for everybody |
| `IgnorePublicAcls` | An ACL for everybody that is already there doesn't count |

The old way with an ACL doesn't work either:

```run
aws s3api put-object-acl --bucket tea-menu --key today/menu.txt --acl public-read
```

## Open, and closed again

"It says no? Then switch that thing off." This is how it happens:

```run
aws s3api delete-public-access-block --bucket tea-menu && aws s3api put-bucket-policy --bucket tea-menu --policy file://$HOME/practice/tea-public.json; curl -s -w 'status: %{http_code}\n' http://localhost:4566/tea-menu/today/menu.txt
```

The guests see the menu. Everybody is happy. And nobody has thought of this:

```run
curl -s -w 'status: %{http_code}\n' http://localhost:4566/tea-menu/secret/chai.txt
```

The policy says `tea-menu/*`, and that is everything. Switch the block on again, all four settings:

```run
aws s3api put-public-access-block --bucket tea-menu --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true; curl -s -o /dev/null -w 'status: %{http_code}\n' http://localhost:4566/tea-menu/secret/chai.txt
```

Closed. But the policy is still there, and only waits for the next one who switches the block off:

```run
aws s3api get-bucket-policy --bucket tea-menu --query Policy --output text
```

So take it away, too:

```run
aws s3api delete-bucket-policy --bucket tea-menu; aws s3api get-bucket-policy --bucket tea-menu
```

`NoSuchBucketPolicy` is what you want to see here. (There is the same block for a whole account, too: `aws s3control put-public-access-block --account-id …`. Then it counts for all
its buckets.)

```quiz
A policy for everybody is already on a bucket. Now you switch on only `BlockPublicPolicy`. Can strangers still read the files?
- [x] Yes, it only refuses new policies
- [ ] No, the bucket is blocked now
- [ ] Only the files that were there before
> For a policy that is already there, you need `RestrictPublicBuckets`. That's why you switch on all four, and delete the policy.
```

## Versions: the old content stays

When you upload a file with the same name, the old one is gone. Unless the bucket keeps **versions**:

```run
aws s3api put-bucket-versioning --bucket tea-menu --versioning-configuration Status=Enabled
```

```run
for price in 4 5; do echo "black tea: $price" | aws s3 cp - s3://tea-menu/today/black.txt; done; aws s3api list-object-versions --bucket tea-menu --prefix today/black.txt --query 'Versions[].[VersionId,IsLatest,Size]' --output text
```

Two versions of one file, each with an ID. Who asks for the file gets the latest. With its ID you get an older one:

```run
OLD=$(aws s3api list-object-versions --bucket tea-menu --prefix today/black.txt --query 'Versions[-1].VersionId' --output text); aws s3api get-object --bucket tea-menu --key today/black.txt --version-id $OLD /tmp/black-old.txt --query VersionId; cat /tmp/black-old.txt
```

## Deleted isn't gone

```run
aws s3 rm s3://tea-menu/today/black.txt; aws s3 ls s3://tea-menu/today/
```

It isn't in the list any more. Now look behind it:

```run
aws s3api list-object-versions --bucket tea-menu --prefix today/black.txt --query '{Versions: Versions[].[VersionId,IsLatest], DeleteMarkers: DeleteMarkers[].[VersionId,IsLatest]}'
```

Both versions are still there. On top of them is a **delete marker**, a small note: "this file is deleted". It has an ID of its own. There are two ways back:

- **Delete the marker.** Then the version below it is the latest again.
- **Copy an old version over it:** `aws s3api copy-object --bucket BUCKET --key FILE --copy-source "BUCKET/FILE?versionId=ID"`. You need this one, too, when a file wasn't
  deleted, but got wrong content.

Take the first way:

```run
MARKER=$(aws s3api list-object-versions --bucket tea-menu --prefix today/black.txt --query 'DeleteMarkers[0].VersionId' --output text); aws s3api delete-object --bucket tea-menu --key today/black.txt --version-id $MARKER > /dev/null; aws s3 cp s3://tea-menu/today/black.txt -
```

**Careful with IDs:** `delete-object` without an ID puts a marker on top, and nothing is lost. With the ID of a version, it deletes this version **for ever**.

Three more things that you should know:

- Versions can't be switched off again, only **suspended**. What is there stays. But from then on, every new file gets the same ID, the word `null`, and writes over the last one with
  this ID. Versions with a real ID stay. A delete marker can have the ID `null`, too.
- What was uploaded before the bucket had versions, and deleted before, too, is gone. Nobody can bring that back.
- On AWS, old versions cost money like all other files. The right answer is a **lifecycle rule**, which deletes old versions after some time, and not to suspend the versions.

```quiz
A bucket has versions, and by mistake somebody runs `aws s3 rm` on a file. What now?
- [ ] The file is lost, you need a backup
- [x] The old version is still there. You take the delete marker away
- [ ] You upload the file again, there is no other way
> Without an ID, deleting only puts a marker on top. The versions below it stay.
```

## A server with a role

A server of the tea shop should show the menu, so it needs the file. The bucket is closed. Give the server a key? Then the key is in the user data, and in the template, and on every server, and it never ends.

AWS has something better: a server can have a **role**. In lab 6.1, a person took on a role. Here the server does, and it needs two policies:

```run
cat ~/practice/tea-trust.json ~/practice/tea-read.json
```

The first is the **trust policy**: who may take on the role? The service `ec2.amazonaws.com`, so servers. The second says what the role may do: read what is under `today/`.

```run
aws iam create-role --role-name tea-server --assume-role-policy-document file://$HOME/practice/tea-trust.json --query Role.Arn --output text && aws iam put-role-policy --role-name tea-server --policy-name read-menu --policy-document file://$HOME/practice/tea-read.json
```

Now a strange extra step. A server can't have the role directly, only an **instance profile**, a box with one role in it. (On AWS, the web console makes it for you, and
nobody notices.)

```run
aws iam create-instance-profile --instance-profile-name tea-server --query InstanceProfile.Arn --output text && aws iam add-role-to-instance-profile --instance-profile-name tea-server --role-name tea-server
```

Order a server with this box. The key pair `acme` and the security group `price-page` are there already; you can log in with them:

```run
aws ec2 run-instances --image-id ami-devlab --instance-type t3.micro --key-name acme --security-group-ids $(aws ec2 describe-security-groups --group-names price-page --query 'SecurityGroups[0].GroupId' --output text) --iam-instance-profile Name=tea-server --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=tea-1}]' --query 'Instances[0].[InstanceId,State.Name]' --output text
```

The helper from lab 6.2 prints the address of a server:

```run
where() { aws ec2 wait instance-running --filters "Name=tag:Name,Values=$1" "Name=instance-state-name,Values=pending,running"; aws ec2 describe-instances --filters "Name=tag:Name,Values=$1" "Name=instance-state-name,Values=running" --query 'Reservations[0].Instances[0].PublicIpAddress' --output text; }; sleep 5; where tea-1
```

On the servers here is a small program, `s3get`. It gets one file from S3 and prints it, with the role of the server:

```run
ssh $(where tea-1) s3get tea-menu/today/menu.txt; ssh $(where tea-1) s3get tea-menu/secret/chai.txt
```

The menu comes, and for the recipe the answer is 403. Nobody has typed a key.

## Where the keys come from

There are keys, but AWS makes them. You know the **metadata address** from lab 6.2, which answers only inside the server. It has the keys of the role, too:

```run
ssh $(where tea-1) 'T=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60"); curl -s -H "X-aws-ec2-metadata-token: $T" http://169.254.169.254/latest/meta-data/iam/security-credentials/tea-server' | jq 'del(.SecretAccessKey, .Token)'
```

Look at `Expiration`: these keys end after some hours, and before that the server gets new ones. They are in no file and in no template, so nobody can forget them in a repository. `s3get`
and all libraries of AWS ask at this address by themselves.

But whoever gets **into** the server can ask there, too. So a role gets only what its server needs.

In a launch template, the box has its own place in the JSON:

```json
{ "IamInstanceProfile": { "Name": "tea-server" } }
```

With `aws ec2 create-launch-template-version --source-version 1`, that is all you have to give: the rest stays as in version 1. And as in lab 6.2, new servers take the **default** version.

```quiz
The menu's server gets a 403. You repair the policy of its role. What do you do with the server?
- [ ] Start a new one, because it has the old rights
- [ ] Log in and copy the new keys to it
- [x] Nothing. AWS looks at the policy at every request
> The keys only say who the server is. What this role may do, AWS looks up every time. On AWS it can take some seconds until a change counts everywhere.
```

## A link that ends

A supplier needs one file. He has no user at AWS, and you won't open the bucket for him. For that there is the **presigned link**:

```run
aws s3 presign s3://tea-menu/secret/chai.txt --expires-in 600
```

It is the address of the file, and behind the `?` is your permission:

| Part | Meaning |
|---|---|
| `X-Amz-Credential` | Who has signed: the ID of your key. (Not its secret) |
| `X-Amz-Date` | When |
| `X-Amz-Expires` | For how many seconds. 7 days at most |
| `X-Amz-Signature` | The signature. If somebody changes one letter of the link, it doesn't fit any more |

Watch one end. This link is good for 5 seconds:

```run
LINK=$(aws s3 presign s3://tea-menu/secret/chai.txt --expires-in 5); curl -s "$LINK"; echo "...waiting"; sleep 6; curl -s "$LINK"; echo
```

First the recipe, then `Request has expired`. And with the same signature, is there more to get?

```run
LINK=$(aws s3 presign s3://tea-menu/secret/chai.txt --expires-in 600); curl -s "$(echo "$LINK" | sed 's:secret/chai:today/menu:')"; echo
```

`SignatureDoesNotMatch`. A link is for exactly one file.

What you should know before you send one:

- **Everybody who has the link can open the file.** AWS doesn't ask who he is. So make the time as short as it can be.
- **Your computer makes the link, AWS doesn't hear about it.** So there is no list of links, and you can't take one back. Only when the key that has signed is deleted, all its links are dead.
- **A link can't do more than you.** If you lose the right to read the file, your links lose it, too.
- **Signed with the keys of a role,** a link ends with these keys, even when it says more hours.

```quiz
You have sent a link for 12 hours, and after 5 minutes you see that it was the wrong person. What helps at once?
- [ ] Ask AWS to delete the link
- [x] Delete the key that has signed it, or move the file away
- [ ] Make a new link: then the old one ends
> AWS checks links, but has no list of them. A second link changes nothing for the first.
```

## Clean up

The server, and then what it was made of. A role can be deleted only when it is out of its box and has no policy any more:

```run
aws ec2 terminate-instances --instance-ids $(aws ec2 describe-instances --filters Name=tag:Name,Values=tea-1 Name=instance-state-name,Values=running --query 'Reservations[].Instances[].InstanceId' --output text) --query 'TerminatingInstances[].CurrentState.Name' --output text
```

```run
aws iam remove-role-from-instance-profile --instance-profile-name tea-server --role-name tea-server; aws iam delete-instance-profile --instance-profile-name tea-server; aws iam delete-role-policy --role-name tea-server --policy-name read-menu; aws iam delete-role --role-name tea-server; aws iam list-roles --query 'Roles[].RoleName' --output text
```

A bucket can be deleted only when it is empty, and old versions count, too. So each version goes by its ID:

```run
aws s3api list-object-versions --bucket tea-menu --output json | jq -r '((.Versions // []) + (.DeleteMarkers // []))[] | "\(.VersionId) \(.Key)"' | while read -r id key; do aws s3api delete-object --bucket tea-menu --key "$key" --version-id "$id" > /dev/null; done; aws s3 rb s3://tea-menu; rm -f /tmp/black-old.txt
```

The files in `~/practice` stay: you can copy them for the task.

## What is different in the real cloud

- **The address** of a file is `https://BUCKET.s3.REGION.amazonaws.com/FILE` there, with **https**. And the name of a bucket is unique in the whole world: `tea-menu` was taken long ago.
- **The trust policy counts there.** Here a server gets the keys of its role, whatever the trust policy says. On AWS it gets none when `ec2.amazonaws.com` isn't in it.
- **Encryption.** On AWS, S3 writes every new file encrypted to its disks, without a word from you. That helps when somebody steals a disk. It doesn't help when the bucket is open: S3
  decrypts for everybody who may read. Here nothing is encrypted.
- **Storage classes.** Files that nobody reads for months can go into a cheaper class (*Infrequent Access*, *Glacier*). Reading them then costs more, or takes hours. The
  emulator only remembers the word.
- **Copies in another region** (*replication*). A bucket is in one region, in several data centers. Who wants a copy far away sets up a rule for it. The
  emulator writes the rule down and copies nothing.

If you have an account of your own (you don't need one for this course): for the bucket and the link, the commands are the same there. Type them on your own computer, not in this VM.
Take an unusual name for the bucket, put in only files that everybody may see, and at the end delete the bucket with all versions. For the server it is only almost so:
`ami-devlab` and `s3get` exist only here. Take an image from AWS's list and `aws s3 cp` in the place of `s3get`. Set a budget alert first, as in lab 6.1, take the smallest type, and
terminate the server on the same day.

Now switch to **Practice**: Karim's contract is still on the internet.
