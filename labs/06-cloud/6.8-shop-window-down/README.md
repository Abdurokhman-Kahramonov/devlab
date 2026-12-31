# The shop window is down

"Good morning," says Nodira. It isn't one. Acme's shop window, the page with the big winter sale, has shown nothing but an error since yesterday evening. The
settings of the page were to move to a new folder, "a change of two minutes". Something went wrong, somebody tried to help, and nobody wrote down what they did.

Two days ago all of it worked. More than one thing is broken, and not everything that is broken can be seen on the page.

**There is no real cloud here.** An emulator in this VM plays AWS: no account, no card, no bill. Never type a real key into this VM.

## What is there

A visitor's request goes this way: load balancer (port 80), target group, one of two servers (port 8080), the app. When a server starts, it gets the text of the page from the
settings, with its role. All of it was built with OpenTofu, as in lab 6.5.

| Thing | What it is |
|---|---|
| `~/shop-window` | The code (`network.tf`, `role.tf`, `servers.tf`), the user data of the servers (`start.sh`), and the state (`terraform.tfstate`) |
| `s3://acme-settings/shop-window/2027/settings.env` | The settings of the page, in their new place. That move was agreed, and they stay there. In the same bucket are the settings of other programs |
| `~/evening.txt` | The team's chat from yesterday evening |
| `~/.ssh/acme` | The key for the servers. `ssh ADDRESS` uses it by itself, for example `ssh 10.250.60.130` |

You are the user `builder`. You may do everything with networks, servers, load balancers, buckets, and users with their roles and keys. (At work that would be far too much for one person.)

The addresses of the servers that run now:

```bash
aws ec2 describe-instances --filters Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].[InstanceId,PublicIpAddress,LaunchTime]' --output text
```

## Your task

1. Find out what is broken, and repair it **in the code**, in `~/shop-window`. Then `tofu plan`, read it, `tofu apply`. What you repair by hand on a server is gone with this server.
2. Find out what else that evening has left behind. Yesterday somebody got into Acme's cloud who shouldn't be able to any more.
3. Write a short **postmortem** (a note about an incident: what happened, how you found it, how you repaired it, what would prevent it) into `~/postmortem.md`.

Leave alone what isn't broken: don't delete the bucket or the state, and don't build everything anew.

## Done when

- In a copy of `~/shop-window`, `tofu plan` says `No changes`.
- Every policy of the servers' role and of the bucket `acme-settings` is in the code, and so are the role and its instance profile. The check compares them, because `tofu plan` doesn't show a policy that somebody has added by hand.
- The load balancer answers every visitor with the text from the settings: twelve requests in a row, from servers of your Auto Scaling group. The settings are only at their new place, with no copy at the old one.
  The servers get the text from there when they start: it isn't written into their user data.
- The check takes one server away. The new one answers with the same text within 90 seconds.
- SSH (port 22) to the servers is open only for the office's address, the one in `network.tf`, or for nobody. *As written:* the check reads this, see below.
- The servers' security group lets the security group of the load balancer in on the port to which the target group sends. Nobody else may use this port, only the office if you like. *As written*, too.
- The role of the servers can read the settings of the shop window, and nothing else in the bucket. It can't write, delete or list anything there, and it can't look into IAM or EC2. The check tries this. It can't try
  everything, so it also reads the role's policies, *as written*: they allow reading these settings, and no other action.
- Nobody without a key gets anything out of the bucket `acme-settings`, and it has no public policy.
- The key that went round that evening is refused, and its user has no active key any more, also no new one.
- The postmortem isn't checked, but the check reminds you if it is missing.

The check takes a minute or two. It never works in your folder: it makes a copy, and only plans there. It takes one server away, and your group brings a new one; entries of servers that are gone are taken out of the target groups. With the servers' role it tries to
write things that must be refused; its own files are called `devlab-check-…`, and it takes them away again. It also tries to write over the settings of the shop window, but with exactly the text that is in the file already, so
nothing gets lost when your role allows it. Don't let `tofu apply` run at the same time.

## Good to know

- **After `tofu apply`, wait for half a minute.** When the launch template has changed, the group replaces its servers.
- **`tofu apply` ends with an error about `CancelInstanceRefresh`?** You have changed the template again while the group was still replacing its servers. The emulator can't stop that. Your change is in the
  cloud and `tofu plan` says `No changes`, but the servers stay old. Wait for half a minute, then replace them by hand:
  `aws autoscaling start-instance-refresh --auto-scaling-group-name shop-window`.
- **Repair one thing, then look again.** The next problem is often only visible when the first one is gone.
- **The same rules as in lab 6.5:** the state stays in the folder, you use only the provider `aws`, and a variable gets its value from a default or from `terraform.tfvars`.
- **Why do the security groups have their rules inside** (`ingress` and `egress` blocks), although the page of the provider recommends resources of their own? With the blocks, the code says "these rules and no
  others", and `tofu plan` also shows a rule that somebody has added by hand. With resources of their own it wouldn't say a word.
- **`already exists`?** `tofu apply` wants to make something that is in the cloud already, but not in the state. Who made it?
  - **You, by hand** (a policy, a role, an instance profile): nothing is lost. Either delete it by hand and apply again, for example `aws iam detach-role-policy` and then `aws iam delete-policy` for a policy that
    is attached to a role. Or keep it, and tell OpenTofu that it belongs to your code: `tofu import aws_iam_policy.NAME ARN`, and `tofu import aws_iam_role.NAME ROLE` for a role. Then apply.
  - **OpenTofu**, in a `tofu apply` that was killed in the middle: click Reset.

## What is different in the real cloud

- **Security groups** are only written down here. This emulator lets everybody in on every port of a server, whatever the rules say. On the real AWS a port 22 that is open for the world is found by strangers
  within minutes, and a load balancer that isn't let in answers with a 504. So the check reads the rules.
- **Replacing the servers.** The real Auto Scaling group replaces one after the other and stops when the new ones are sick. Then the old ones would have gone on, and the page with them. This emulator replaces all at once.
- **Sick servers.** The real group also throws away a server that the load balancer calls sick, and starts another one, again and again. This emulator only replaces servers that are gone.
- **Who did what?** The real AWS writes down each change with its time and its key (the service is called CloudTrail). It would have told you in a minute who changed what. This emulator has nothing like that.
- **Keys in the wrong place.** The real AWS looks for its keys in public places on the internet and warns you. In a private chat nobody looks for you.

## Commands you'll use

`curl`, `tofu plan`, `tofu apply`, `tofu output`, `ssh`, `aws elbv2 describe-target-groups`, `aws elbv2 describe-target-health`, `aws ec2 describe-instances`,
`aws ec2 describe-security-groups`, `aws s3 ls`, `aws s3 cp`, `aws iam list-access-keys`, `aws iam get-access-key-last-used`.
