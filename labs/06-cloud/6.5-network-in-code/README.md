# The network in code

Acme's web page is moving to the cloud: a load balancer and two servers, as you have built them once before. On Monday, Timur clicked it all together, and
it worked. On Tuesday he made the same again for a test, and forgot one rule. Nobody found it for three hours.

Nodira has deleted both. "This time we write it down," she says. "In code. Whoever runs it gets exactly this network, today and in a year." And Karim is
already waiting for version 2 of the page.

**There is no real cloud here.** An emulator in this VM plays AWS: no account, no card, no bill. Never type a real key into this VM.

## What is there

| Thing | What it is |
|---|---|
| `~/shop-window/main.tf` | The beginning of the code: which provider, which region. The cloud itself is still empty |
| `~/shop-window/start.sh` | The user data of the servers. It starts the app, version `v1`, on port 8080 |
| `ami-devlab` | The image for the servers, as in lab 6.2. The app is in it |

You are the user `builder`. You may do everything with networks, servers and load balancers, and nothing else.

**OpenTofu** (the command is `tofu`) reads the `.tf` files of a folder and builds what they describe. The tutorial shows it with a small tea shop.
Its code is in `~/practice/tea`: an example of each part that you need here. Copying from it is fine.

## Your task

1. Describe the network in `~/shop-window`, and build it: a **VPC** (your own network in the cloud) with two subnets in two zones, `us-east-1a` and
   `us-east-1b`, and a way to the internet.
2. Put an **Application Load Balancer** in it that answers everybody on port 80. Behind it: two servers in an **Auto Scaling group** (it keeps as many servers
   running as you say), one in each zone. They start from a launch template with `start.sh` as their user data. Only the load balancer may go to them, on port 8080.
3. When the page comes from both servers, bring version 2: write `v2` instead of `v1` in `start.sh`, read the plan, and apply it. At the end no server with
   `v1` is left.

What you call things is up to you, and how many files you write, too. Fixed are only the folder, the two ports, the zones, and these rules:

- **Everything is in the folder** (and no file in it is bigger than 5 MB), also the state (the file `terraform.tfstate`, where OpenTofu notes what it has built). A variable gets its value from a default or from
  `terraform.tfvars`, not from the command line.
- **In the user data are only names and fixed values,** no ids that exist only after `tofu apply`. Otherwise nobody can say beforehand how a new server will look.
- **Only the provider `aws`**, and no modules from the internet. Modules of your own, in a folder inside `~/shop-window`, are fine.

## Done when

- In a copy of `~/shop-window`, `tofu plan` says `No changes`.
- These parts of your network are all in the state, none was made by hand: subnets, route tables, internet gateways with a route, security groups, load balancers, target groups,
  Auto Scaling groups with their launch template, and servers. And no security group has a rule in a direction (in or out) about which your code says nothing.
- New servers start with the image and the user data of your code: the Auto Scaling group uses a launch template (the block `launch_template`, not `mixed_instances_policy`) that says the same.
- The load balancer (an Application Load Balancer) answers from two servers in two zones, all of them with version `v2`.
- Each server that answers belongs to an Auto Scaling group. The check takes one away, and with it the entries of all servers that are gone from the target groups. At least 9 of 10 requests still get the page, and a new server answers within 90 seconds.
- Visitors from the internet reach the load balancer on port 80: it isn't an internal one, and its subnets have a route to an internet gateway of this network. And its security
  group lets it go out to the servers. *As written:* the check reads this, see below.
- The servers' security group lets in only the group of the load balancer, and only on port 8080 (tcp). Every server needs that rule, and none
  is in the group `default`: on AWS, everything in that group may go to everything else in it. *As written*, too.

The check needs a minute or two. It never works in your folder: it makes a copy, and only plans there. The one thing of yours that it changes is the server that it takes
away, and your Auto Scaling group brings a new one. Don't let `tofu apply` run at the same time.

## Good to know

- Build in steps: some blocks, `tofu plan`, `tofu apply`, then the next ones. The first load balancer and the servers can take more than a minute.
- **Rules of a security group** can be blocks inside it (`ingress`, `egress`) or resources of their own. The page of the provider recommends the second way. We take the
  blocks here: when a group has at least one `ingress` block, `tofu plan` also shows an incoming rule that somebody has added by hand (the same for `egress`). Without any block it says
  nothing about such a rule. Both ways pass. A `dynamic` block whose list is known only after `tofu apply` (ids, for example) counts as no block: write the blocks out.
- **`already exists`?** When `tofu apply` is killed in the middle, something can be in the cloud that isn't in the state. Delete it with `aws`, and apply again.
- **A target group can't change its port**, it can only be made new, and the old one is still in use then. So give it a `name_prefix` (6 characters at most) instead of a
  `name`, and `create_before_destroy` in a `lifecycle` block.
- **`tofu apply` ends with an error about `CancelInstanceRefresh`?** You have changed the template again while the group was still replacing its servers. The emulator can't stop that. The
  new template is there and `tofu plan` says `No changes`, but the servers stay old. Wait for half a minute, then replace them by hand:
  `aws autoscaling start-instance-refresh --auto-scaling-group-name NAME`.
- **All servers come from the group.** A single server in the code (`aws_instance`) with your launch template doesn't work here: `tofu plan` wants to make it new every time, because the
  emulator doesn't say from which template it came.
- If the page doesn't come: `aws elbv2 describe-target-health --target-group-arn …` says what the load balancer thinks of each server.

## What is different in the real cloud

- **Version 2.** When an Auto Scaling group replaces its servers (an *instance refresh*), the real AWS does it one after the other, and visitors notice nothing. This emulator
  replaces all of them at once, so the page is gone for some seconds.
- **Security groups and routes** are only written down here. The emulator's load balancer reaches the servers without any rule and without a route. On the real AWS, one
  missing line means that nobody sees the page. So the check reads them.
- **Servers that are sick.** With `health_check_type = "ELB"`, the real group also replaces a server that runs but doesn't answer. Here it replaces only one that is gone.
- **Another route table for a subnet.** The emulator can't change an association that is there (`ReplaceRouteTableAssociation`), so `tofu apply` fails. Make it new:
  `tofu apply -replace=aws_route_table_association.NAME`.
- **Time.** A real load balancer needs two or three minutes until it is there.
- **The state** is a file on your disk here. At work that is wrong: a colleague doesn't have it, and two people can build at the same time. There it lies in a place for
  everybody, with a lock. Lab 9.1 is about that.
- **Not here, only to read (the tutorial says more):** private subnets with a NAT gateway, more servers when many visitors come, and HTTPS with a certificate.
- **The bill.** A load balancer costs money every hour, also without visitors. What was built from code is also quickly gone: `tofu destroy`.

## Commands you'll use

`tofu init`, `tofu fmt`, `tofu validate`, `tofu plan`, `tofu apply`, `tofu state list`, `tofu output`, `curl`,
`aws elbv2 describe-target-health`, `aws autoscaling describe-auto-scaling-groups`, `aws ec2 describe-instances`.
