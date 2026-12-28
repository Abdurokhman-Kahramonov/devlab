In Module 2 you put apps on servers that were already there. In the cloud, a server is something that you order with one command, and throw away with
another one. Here you learn it in a small tea shop of its own, so the real task stays untouched.

You will start a server, find out why nobody reaches it, open its door exactly as far as needed, and then write everything down in a
template, so that the next server needs no hand at all.

**There is no real cloud here.** An emulator in this VM plays AWS. There is no account and no bill. Never type a real key into this VM.

Press **Run it** to try each command in the terminal. Stay in one terminal: it remembers some names for you.

## Where do the servers stand?

AWS has data centers in many places of the world. A **region** is one such place with several data centers, for example `us-east-1` in Virginia:

```run
aws ec2 describe-regions --query 'Regions[].RegionName' --output text
```

The servers of one region aren't seen in another one, and neither are their security groups, key pairs and templates. Inside a region there are several
**availability zones**: groups of data centers, each with its own power and apart from the others, so that a fire or a power cut doesn't take all of them:

```run
aws ec2 describe-availability-zones --query 'AvailabilityZones[].[ZoneName,State]' --output text
```

Everything here happens in `us-east-1`. The terminal knows that already.

## What is a server made of?

First the **image** (AMI): the disk that a server starts with. There are very many. Acme has one of its own:

```run
aws ec2 describe-images --owners self --query 'Images[].[ImageId,Name]' --output text
```

Then the **type**: how many processors, how much memory (in MiB).

```run
aws ec2 describe-instance-types --instance-types t3.micro --query 'InstanceTypes[].[InstanceType,VCpuInfo.DefaultVCpus,MemoryInfo.SizeInMiB]' --output text
```

The letter is the family, the number the generation, and the word the size. A bigger type costs more, also when it has nothing to do.

## A key for the door

You log in to a server with an SSH key, as in Module 1. AWS keeps the public part and puts it into new servers. The private part it shows you **only
this once**, so it goes right into a file that only you can read:

```run
(umask 077 && aws ec2 create-key-pair --key-name tea-key --key-type ed25519 --query KeyMaterial --output text > ~/.ssh/tea-key) && ls -l ~/.ssh/tea-key
```

If you lose this file, nobody can give it to you again.

## A server, and a script for its first start

A new server is empty: Ubuntu, and nothing runs. **User data** is a script that you give it on its way. The server runs it by itself, at its first start, as root:

```run
cat ~/practice/tea-start.sh
```

| Part | Meaning |
|---|---|
| `#!/usr/bin/env bash` | A script has to start with `#!` and the program that reads it. Otherwise the server doesn't know that this is a script |
| `echo …` | Goes into a log. You'll see it soon |
| `cat >/etc/rc.local <<'END'` | Writes a second script into the server. `/etc/rc.local` runs at **every** start |
| `… /opt/go-hello >>… &` | Starts the app in the background |
| `/etc/rc.local` | And now, for the first time, by hand |

The server also needs a **security group**, its firewall. A new one, with nothing in it:

```run
aws ec2 create-security-group --group-name tea-door --description "The door of the tea shop"
```

It has an ID, `sg-…`. The terminal keeps it for you under the name `TEA`:

```run
TEA=$(aws ec2 describe-security-groups --group-names tea-door --query 'SecurityGroups[0].GroupId' --output text); echo $TEA
```

Now order the server:

```run
aws ec2 run-instances --image-id ami-devlab --instance-type t3.micro --key-name tea-key --security-group-ids $TEA --user-data file://$HOME/practice/tea-start.sh --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=tea-1}]' --query 'Instances[0].[InstanceId,State.Name]' --output text
```

`pending`: it is on its way. A server has only an ID; its name is a **tag**, a label that you stick on it.

You'll need the address of a server often, so here is a small helper for this terminal. It waits until the server runs, and prints its public address:

```run
where() { aws ec2 wait instance-running --filters "Name=tag:Name,Values=$1" "Name=instance-state-name,Values=pending,running"; aws ec2 describe-instances --filters "Name=tag:Name,Values=$1" "Name=instance-state-name,Values=running" --query 'Reservations[0].Instances[0].PublicIpAddress' --output text; }; where tea-1
```

## Why does nobody answer?

The app should run by now. Ask it:

```run
curl -m 3 http://$(where tea-1):8080
```

It takes three seconds, and then: `Connection timed out`. Without `-m 3` you would wait for minutes. The security group has no rule, so it lets nothing in. And it doesn't tell you: it just
throws your packets away.

Open port 8080, but only for you. For the servers, this VM is your laptop, and its address is `10.250.60.128`. `/32` means "exactly this one
address":

```run
aws ec2 authorize-security-group-ingress --group-id $TEA --protocol tcp --port 8080 --cidr 10.250.60.128/32 --query Return
```

```run
curl -m 3 http://$(where tea-1):8080
```

There it is, and at once: you don't have to restart anything when a rule changes. (*Ingress* means "what comes in".)

And what if the door is open, and nobody is at home? Open one more port, where no program listens:

```run
aws ec2 authorize-security-group-ingress --group-id $TEA --protocol tcp --port 9000 --cidr 10.250.60.128/32 --query Return; curl -m 3 http://$(where tea-1):9000
```

This time no waiting: `Couldn't connect to server`, after 0 ms. (Other programs say `Connection refused`.) The difference tells you where to look:

| What you see | What it means | Where to look |
|---|---|---|
| Nothing, then `timed out` | The packets got lost | Security group, wrong address, server is off |
| `Couldn't connect` or `refused`, at once | They got there, but no program listens | The app: its log, its port |

Close it again. *Revoke* takes a rule away:

```run
aws ec2 revoke-security-group-ingress --group-id $TEA --protocol tcp --port 9000 --cidr 10.250.60.128/32 --query Return
```

```quiz
A colleague says: "The page doesn't load, the browser turns and turns, and then it gives up." What do you look at first?
- [ ] Whether the app has crashed
- [x] The security group
- [ ] Whether the disk is full
> When a server is reachable and only the app is missing, the answer comes at once: refused. Waiting means that packets get lost.
```

## Only "allow", and answers always get back

What may come **in**? Protocol, first port, last port, from where:

```run
aws ec2 describe-security-groups --group-ids $TEA --query "SecurityGroups[0].IpPermissions[].[IpProtocol,FromPort,ToPort,join(' ',IpRanges[].CidrIp)]" --output text
```

And what may go **out** (*egress*)?

```run
aws ec2 describe-security-groups --group-ids $TEA --query "SecurityGroups[0].IpPermissionsEgress[].[IpProtocol,join(' ',IpRanges[].CidrIp)]" --output text
```

- **In:** only what is in the list. What no rule allows stays out.
- **Out:** a new group has one rule for that, and it allows everything (`-1` is "every protocol", `0.0.0.0/0` is "every address").
- There is no rule that **forbids**. If one rule is too wide, a second one can't repair it. You have to take the wide one away.
- A server can be in several groups. Then everything counts that one of them allows.
- **Answers always get back.** You allowed only the way in to port 8080, and still the page came out to you. A security group remembers who has
  asked.

```quiz
A group allows port 22 from `0.0.0.0/0`, which means everybody. You add a rule: port 22 from `10.250.60.128/32`. Who gets in?
- [ ] Only 10.250.60.128
- [x] Everybody, as before
- [ ] Nobody, the two rules are against each other
> Rules only allow. One that allows less takes nothing away from one that allows more.
```

## Look inside

For SSH the group needs a rule, too:

```run
aws ec2 authorize-security-group-ingress --group-id $TEA --protocol tcp --port 22 --cidr 10.250.60.128/32 --query Return
```

What did the script do at the first start? Everything that it said is in one log:

```run
ssh -i ~/.ssh/tea-key $(where tea-1) cat /var/log/cloud-init-output.log
```

When a new server doesn't do what it should, look here first. On a real server there is more in it, because more is set up at the first start.

A server can also ask who it is. For that, every server has the **metadata address** `169.254.169.254`. It answers only from inside. First you
get a token, then you ask with it:

```run
ssh -i ~/.ssh/tea-key $(where tea-1) 'T=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60"); curl -s -H "X-aws-ec2-metadata-token: $T" http://169.254.169.254/latest/meta-data/instance-id; echo; curl -s -H "X-aws-ec2-metadata-token: $T" http://169.254.169.254/latest/user-data'
```

The first line is the ID of the server. And what comes then? Your whole user data, to be read by **every program** on this server. And from outside, everybody
who has the right to can ask AWS for it:

```run
aws ec2 describe-instance-attribute --instance-id $(aws ec2 describe-instances --filters Name=tag:Name,Values=tea-1 Name=instance-state-name,Values=running --query 'Reservations[0].Instances[0].InstanceId' --output text) --attribute userData --query UserData.Value --output text | base64 -d
```

So **no password and no key belongs into user data**.

```quiz
Your app needs a password. A colleague writes it into the user data: "It's base64, nobody can read it." Is he right?
- [ ] Yes, base64 is encrypted
- [x] No, anybody can turn base64 back
- [ ] Yes, as long as port 22 is closed
> Base64 is only another way of writing, as you saw: `base64 -d`. There is no key in it.
```

## Once is not always

User data runs **once**, at the first start. What happens when you stop the server and start it again?

```run
ID=$(aws ec2 describe-instances --filters Name=tag:Name,Values=tea-1 Name=instance-state-name,Values=running --query 'Reservations[0].Instances[0].InstanceId' --output text); aws ec2 stop-instances --instance-ids $ID --query 'StoppingInstances[0].CurrentState.Name' && aws ec2 wait instance-stopped --instance-ids $ID && aws ec2 start-instances --instance-ids $ID --query 'StartingInstances[0].CurrentState.Name'
```

```run
sleep 5; curl -m 3 http://$(where tea-1):8080; ssh -i ~/.ssh/tea-key $(where tea-1) cat /var/log/cloud-init-output.log
```

The app is back, but the log still has only one line. So it wasn't the user data that started it: it was `/etc/rc.local`, which runs at every start. If the user data
had only started the app, it would be gone now.

(On AWS the server would have a **new** public address after this. Here it gets the old one.)

## Never by hand again

The command for `tea-1` was long. In half a year, nobody knows it any more. A **launch template** keeps all of it at AWS:

```run
cat ~/practice/tea-server.json
```

Two things are missing: the group's ID, and the user data. In a template it has to be **base64**. (`run-instances` did that for you before.) `jq` puts both in:

```run
jq --arg group $TEA --arg text "$(base64 -w0 ~/practice/tea-start.sh)" '.SecurityGroupIds = [$group] | .UserData = $text' ~/practice/tea-server.json > ~/practice/tea-full.json; cat ~/practice/tea-full.json
```

```run
aws ec2 create-launch-template --launch-template-name tea --launch-template-data file://$HOME/practice/tea-full.json --query 'LaunchTemplate.[LaunchTemplateName,LatestVersionNumber]' --output text
```

Now a server is one short command, for everybody:

```run
aws ec2 run-instances --launch-template LaunchTemplateName=tea --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=tea-2}]' --query 'Instances[0].InstanceId' --output text; sleep 5; curl -m 3 http://$(where tea-2):8080
```

Nobody has logged in to `tea-2`, and it works. This is the real test: a server is written down completely only when a **new** one works by itself.

## A better version

The shop wants black tea. A template can't be changed, but it can have a new **version**. `--source-version 1` means: like version 1, except for what I say:

```run
sed 's/green-tea/black-tea/' ~/practice/tea-start.sh > ~/practice/tea-start2.sh; aws ec2 create-launch-template-version --launch-template-name tea --source-version 1 --launch-template-data "$(jq -n --arg text "$(base64 -w0 ~/practice/tea-start2.sh)" '{UserData: $text}')" --query 'LaunchTemplateVersion.[VersionNumber,DefaultVersion]' --output text
```

```run
aws ec2 run-instances --launch-template LaunchTemplateName=tea --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=tea-3}]' --query 'Instances[0].InstanceId' --output text; sleep 5; curl -m 3 http://$(where tea-3):8080
```

Still green! Who names no version gets the **default** version, and that is still 1. So nobody gets a new version by accident. You say when it is good:

```run
aws ec2 modify-launch-template --launch-template-name tea --default-version 2 --query 'LaunchTemplate.DefaultVersionNumber'; aws ec2 run-instances --launch-template LaunchTemplateName=tea --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=tea-4}]' --query 'Instances[0].InstanceId' --output text; sleep 5; curl -m 3 http://$(where tea-4):8080
```

And version 1? It is still there, and everybody who may read templates can read it, with its user data. If something was in it that nobody should see, it has to go:

```run
aws ec2 delete-launch-template-versions --launch-template-name tea --versions 1 --query 'SuccessfullyDeletedLaunchTemplateVersions[].VersionNumber'; aws ec2 describe-launch-template-versions --launch-template-name tea --query 'LaunchTemplateVersions[].[VersionNumber,DefaultVersion]' --output text
```

```quiz
You have made version 2 of a template and set it as the default. What happens to the servers that run already?
- [ ] They restart with version 2
- [x] Nothing. Only new servers are made from it
- [ ] They get the new user data, but the old image
> A template is a recipe, not a remote control. To change running servers, you replace them. You'll do that in lab 6.5.
```

## A group that names a group

Until now, only your laptop gets in. The server `visitor` doesn't:

```run
ssh visitor curl -s -m 3 http://$(where tea-4):8080; echo "result: $?"
```

(28 is curl's number for "timed out".) You could allow visitor's address. But servers come and go, and each new one has another address. So a
rule can name a **security group** in the place of an address: all servers that are in it, now and later.

```run
VISITOR=$(aws ec2 describe-security-groups --group-names visitor --query 'SecurityGroups[0].GroupId' --output text); aws ec2 authorize-security-group-ingress --group-id $TEA --protocol tcp --port 8080 --source-group $VISITOR --query Return
```

```run
ssh visitor curl -s -m 3 http://$(where tea-4):8080
```

And `office`? It isn't in this group, so it stays outside:

```run
ssh office curl -s -m 3 http://$(where tea-4):8080; echo "result: $?"
```

This is how it is done in big networks: "the database lets in the group of the app servers", and not a list of fifty addresses.

## Over the bridge

Many companies let nobody log in to their servers from outside. There is one server for that, and the others let in only this one. At Acme it is `office`. SSH can go
over it by itself, with `-J` (*jump*). Let `office` in, and take your own way away:

```run
OFFICE=$(aws ec2 describe-security-groups --group-names office --query 'SecurityGroups[0].GroupId' --output text); aws ec2 authorize-security-group-ingress --group-id $TEA --protocol tcp --port 22 --source-group $OFFICE --query Return; aws ec2 revoke-security-group-ingress --group-id $TEA --protocol tcp --port 22 --cidr 10.250.60.128/32 --query Return
```

```run
ssh -i ~/.ssh/tea-key $(where tea-4) hostname; echo "directly: $?"; ssh -J office -i ~/.ssh/tea-key $(where tea-4) hostname; echo "over office: $?"
```

Your private key stays here, on your laptop. `office` only passes the connection on and never sees it.

## Clean up

A server that nobody needs costs money at AWS, day and night. So throwing away belongs to it:

```run
aws ec2 terminate-instances --instance-ids $(aws ec2 describe-instances --filters 'Name=tag:Name,Values=tea-*' Name=instance-state-name,Values=running --query 'Reservations[].Instances[].InstanceId' --output text) --query 'TerminatingInstances[].CurrentState.Name' --output text
```

*Terminate* is for ever: the server is gone, and the disk that it started with, too. (*Stop* only switches it off.) Then what it was made of:

```run
sleep 5; aws ec2 delete-launch-template --launch-template-name tea --query LaunchTemplate.LaunchTemplateName; aws ec2 delete-security-group --group-id $TEA; aws ec2 delete-key-pair --key-name tea-key; rm -f ~/.ssh/tea-key ~/practice/tea-full.json ~/practice/tea-start2.sh
```

`~/practice/tea-start.sh` and `tea-server.json` stay: you can copy them for the task.

## What is different in the real cloud

- **A server is a virtual machine there,** and needs a minute or more, not three seconds. Here it is a container.
- **Private addresses.** A rule that names a group counts there only for the private addresses of its servers (172.31.…). Here a server answers only at its
  public one, also when `visitor` or `office` asks.
- **`systemd` starts the apps there,** with a service as in lab 1.6, and not `/etc/rc.local`.
- **You log in as `ubuntu` or `ec2-user` there,** depending on the image, and not as `root`.
- **It costs money there:** a running server by the second, its disk also when it is stopped.

If you have an account of your own (you don't need one for this course): almost the same commands work there. Type them on your own computer, not in this VM, with an image from AWS's list, and your own address in
the place of 10.250.60.128. Set a budget alert first, as in lab 6.1, take the smallest type, and terminate the server on the same day. Then look into *EC2 → Volumes* and *Elastic IPs*: what is left there costs money, too.

Now switch to **Practice**: Timur's server is dead, and Nodira is waiting.
