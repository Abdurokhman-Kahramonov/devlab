In lab 6.2 you started one server in a network that AWS had already made. Real pages have a network of their own: with a door, with walls inside, and with more than
one server behind one address. That is a lot to click. So you write it down, and a program builds it.

Here you do it for a small tea shop, in a folder and a network of its own. The real task stays untouched.

**There is no real cloud here.** An emulator in this VM plays AWS. There is no account and no bill. Never type a real key into this VM.

Press **Run it** to try each command in the terminal. Stay in one terminal: it remembers the folder.

## The plan of the house

This is what you will have at the end:

```
 guests in the internet
        |
        v
 [ internet gateway ]                      the door of the network
        |
 +------|------------------ VPC 10.30.0.0/16 ----------------------+
 |      v                                                          |
 |  [ load balancer, port 80 ]             stands in both zones    |
 |      |                                                          |
 |      |     zone us-east-1a                zone us-east-1b       |
 |  +---|---------------------------+  +------------------------+  |
 |  |   v    subnet "garden"        |  |  subnet "terrace"      |  |
 |  |  [ server, port 8080 ]        |  |  (still empty)         |  |
 |  +-------------------------------+  +------------------------+  |
 +-----------------------------------------------------------------+
```

| Word | Meaning |
|---|---|
| **VPC** | A network of your own in the cloud. Nobody else is in it |
| **Subnet** | A part of its addresses, in exactly one zone |
| **Zone** | A data center (or some, close together) with its own power and its own lines. `us-east-1a` and `us-east-1b` don't fail together |

## OpenTofu, first card: the code

```run
cd ~/practice/tea && cat main.tf
```

A `.tf` file consists of **blocks**. `terraform` and `provider` say which program talks to AWS. Each `resource` is one thing that should exist: its type, a name that
is used only in the code, and its settings.

Look at `vpc_id = aws_vpc.tea.id`. This is a **reference**: "the id of that network there". You don't know this id yet, and you don't need to. OpenTofu sees that
the network has to come first, and you never write an order anywhere.

All `.tf` files in a folder belong together. The folder `later` isn't read, so the rest of the shop waits there.

## OpenTofu, second card: init, plan, apply

`init` gets the provider. You need it once in each folder:

```run
tofu init
```

`plan` compares the code with the cloud. It changes nothing:

```run
tofu plan
```

Read it from the end: `Plan: 2 to add, 0 to change, 0 to destroy.` And `(known after apply)` is what only AWS can say, an id for example. Now build it. It shows the plan once more and
asks. Type `yes`:

```run
tofu apply
```

```run
tofu plan
```

`No changes.` You haven't said "make a network", you have said "there should be one", and there is. OpenTofu has noted in the file `terraform.tfstate` which thing in the cloud belongs to which
block. This is the **state**. Never delete it: without it, OpenTofu knows nothing of what it has built.

```quiz
You run `tofu apply` twice, without a change in between. What happens at the second time?
- [ ] There are two networks
- [x] Nothing
- [ ] An error, because the network is already there
> The code says what there should be. If it is there, there is nothing to do.
```

## Your own block: the terrace

The shop needs a second subnet, in another zone. This block you write yourself, in a new file: `nano terrace.tf`. The subnet `garden` in `main.tf` is your pattern. Four
things are different:

- its name in the code is `terrace`
- its zone is `us-east-1b`
- its addresses are `10.30.2.0/24`: two subnets can't share any
- its place is the file `terrace.tf`, because one block belongs in one file only

Save it with Ctrl+O and Enter, leave with Ctrl+X, and ask OpenTofu what it thinks of it:

```run
tofu plan
```

`Plan: 1 to add, 0 to change, 0 to destroy.` The garden isn't in the plan: it is there already. An error instead? Read its first line, it names the file and the line. If you are stuck, this
puts our block into your file:

```run
cp later/0-terrace.tf terrace.tf
```

## A door for the network

A new VPC has no way out and no way in. The next file gives it a way to the internet:

```run
cp later/1-street.tf . && cat 1-street.tf
```

Three things belong together:

- The **internet gateway** is the door.
- The **route table** is the sign on the wall: everything for `0.0.0.0/0`, that is, for all addresses outside, goes to the door.
- The **association** says which subnet reads this sign. If you forget it, the subnet reads the network's main table, and there is no door on that.

A subnet with such a sign is called a **public** one. Nothing else makes it public: there is no switch for it.

```run
tofu apply -auto-approve
```

(`-auto-approve` doesn't ask. That is fine for practice. At work you read the plan first.)

```quiz
A server has a public address, but nobody can reach it. Its subnet has no association. What is missing?
- [x] The way: this subnet has no route to the internet gateway
- [ ] A second server
- [ ] A bigger network
> An address alone is no way. In the real cloud this is one of the first places to look.
```

## Groups that name groups

A **security group** is a list of who may come in. The guests may talk to the waiter, and only the waiter may go into the kitchen:

```run
cp later/2-groups.tf . && cat 2-groups.tf
```

Look at the second group. Its source is no address but **another group**: `security_groups = [aws_security_group.waiter.id]`. Load balancers and servers get new addresses again and again. "Whoever
is in the group of the waiter" is always right.

And look at `egress`: what may go out. AWS gives a new group a rule that lets everything out. **OpenTofu takes it away** if it isn't in the code. Without this block, the waiter hears the guests, but he can't
walk to the kitchen.

```run
tofu apply -auto-approve
```

```quiz
The kitchen lets in `0.0.0.0/0` on port 8080, "because the waiter's address changes". What is wrong with that?
- [ ] Nothing, the port is right
- [x] Everybody in the world can go into the kitchen, past the waiter
- [ ] The waiter can't come in any more
> The source is the group of the waiter. Then his address may change as often as it likes.
```

(In this emulator the rules between a load balancer and its servers are only written down. On the real AWS a wrong one means: no tea.)

## The load balancer and its list

```run
cp later/3-waiter.tf . && cat 3-waiter.tf
```

| Block | What it is |
|---|---|
| `aws_lb` | The **load balancer**: one address for all guests. It needs subnets in at least two zones |
| `aws_lb_target_group` | The **list** of the servers behind it. Every 5 seconds it asks each of them for `/health`, and only who answers gets guests |
| `aws_lb_listener` | The **ear**: whoever comes to port 80 is sent to this list |

```run
tofu apply -auto-approve
```

`output` in the code has given you the address:

```run
curl -s -w '\nstatus: %{http_code}\n' "$(tofu output -raw url)"
```

`503`: the waiter stands there, but his list is empty.

## Servers that nobody starts

You could write a server into the code now. But then it would be exactly one, and when it dies, it stays dead until somebody runs `tofu apply`. Better is an **Auto Scaling
group**. It knows how many servers there should be, and it makes them itself, from a launch template:

```run
cp later/4-kitchen.tf . && cat 4-kitchen.tf
```

`min_size` and `max_size` are both 1, so there is always one. `vpc_zone_identifier` is a strange name for a simple thing: the subnets in which it may start servers. With
`target_group_arns` it writes each new server into the list of the load balancer.

`filebase64(...)` reads the file `tea.sh`, the user data, as you know it from lab 6.2.

```run
tofu apply -auto-approve
```

Give it half a minute, and then:

```run
curl -s -w 'status: %{http_code}\n' "$(tofu output -raw url)"
```

And what does the list say?

```run
aws elbv2 describe-target-health --target-group-arn "$(aws elbv2 describe-target-groups --names tea-kitchen --query 'TargetGroups[0].TargetGroupArn' --output text)" --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text
```

## Take it away

Nobody has started this server by hand. So what happens when it is gone? First keep the address, so that no request has to wait for `tofu`:

```run
url=$(tofu output -raw url); echo "$url"
```

Then one guest per second, for 40 seconds:

```run
aws ec2 terminate-instances --instance-ids "$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names tea-kitchen --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)" --query 'TerminatingInstances[].InstanceId' --output text; for i in $(seq 40); do curl -s -m 1 -o /dev/null -w '%{http_code} ' "$url"; sleep 1; done; echo
```

First there is nothing (`000`) or an error, and after some 20 seconds `200` comes back. The group has seen that a server is missing and has made a new one. Nobody got up at night for it.

And `tofu plan`? It says `No changes`. The code says "one server", and there is one. That it is another one than before is a matter for the group.

```quiz
The tea shop was closed for 20 seconds. What would have helped?
- [ ] A faster server
- [x] A second server, and best in another zone
- [ ] Running `tofu apply` at once
> The load balancer sends the guests to the ones that are still there. In another zone, they also survive when a whole data center has no power.
```

## Read the plan before you say yes

Every line of a plan begins with a sign. This is the most important table here:

| Sign | Meaning |
|---|---|
| `+` | Will be made |
| `~` | Will be changed, and stays the same thing |
| `-` | Will be deleted |
| `-/+` | Will be **deleted and made again** |
| `+/-` | The same in the other order: the new one first, then the old one goes (`create_before_destroy` in the code) |

Somebody wants other addresses for the network, one small number. Look only at the plan:

```run
cp main.tf main.keep; sed -i 's/10\.30\.0\.0/10.31.0.0/' main.tf; tofu plan -no-color | grep -E '^  #|^Plan:|forces'; mv main.keep main.tf
```

`must be replaced`, almost everywhere. A VPC can't change its addresses. So it would be deleted and made again, and with it everything that stands in it. (The last part of the command has put the old
code back.)

```quiz
You have changed one word, and the plan says: `Plan: 9 to add, 0 to change, 9 to destroy.` What do you do?
- [ ] `yes`, it was only one word
- [x] Stop, and look for the line that says `# forces replacement`
- [ ] Run the plan again
> This line names the setting that is to blame. Then decide whether you really want that, and when.
```

## New tea in old cups

Black tea instead of green tea: one word in the user data.

```run
sed -i 's/green-tea/black-tea/' tea.sh && tofu plan -no-color | grep -E '^  #|^Plan:'
```

Two times "updated in-place", nothing is deleted. That sounds good. Apply it, and order:

```run
tofu apply -auto-approve >/dev/null; sleep 15; curl -s "$(tofu output -raw url)"
```

Still green tea! User data runs only once, when a server starts for the first time. The template has a new version, and the group knows it, but the old server is still there, and it is well.
Somebody has to replace it. This is called an **instance refresh**:

```run
aws autoscaling start-instance-refresh --auto-scaling-group-name tea-kitchen --query InstanceRefreshId --output text; sleep 40; curl -s "$(tofu output -raw url)"
```

Black tea. So that nobody has to remember this, the resource `aws_autoscaling_group` has a block with the same name, `instance_refresh`. Then `tofu apply` starts one whenever `version` in
the block `launch_template` has changed. So this has to be `aws_launch_template.kitchen.latest_version`, a new number each time. The word `"$Latest"` stays the same word, and nothing would start.

```quiz
The template has a new version, `tofu plan` says `No changes`, and the page still shows the old one. Why?
- [x] The servers that run were made from the old version, and nobody has replaced them
- [ ] The state is broken
- [ ] The load balancer keeps old pages
> A plan compares the code with the settings in the cloud. It doesn't look into the servers.
```

## Rooms without a door (only to read)

The servers of the tea shop stand in a public subnet. The security group protects them, but it is the only wall. In most companies there is a second one:

```
 public subnets     load balancer, NAT gateway      route 0.0.0.0/0 -> internet gateway
 private subnets    servers, databases              route 0.0.0.0/0 -> NAT gateway
```

From the internet there is no way into a **private** subnet, whatever the security groups say. But the servers have to get out sometimes, for updates for example. For that there is the **NAT gateway**: it
sends their questions out under its own address and brings the answers back. Nobody outside can begin a talk with them. It costs money every hour, and for every gigabyte. A small shop
often does without.

Two more things that you will meet at work, and that this emulator doesn't have:

- **Scaling by load:** the group gets a rule such as "keep the processors at 50 %", and makes more servers when many guests come, up to `max_size`.
- **HTTPS:** the listener is on port 443 and has a certificate, which AWS makes for you and renews. Port 80 then only says "go to the other one".

## What is different in the real cloud

- An instance refresh goes one server after the other there, and waits until each new one is well. Here all are replaced at once.
- Security groups and routes really decide there. Here a load balancer reaches its servers without them.
- A real load balancer needs two or three minutes until it is there.
- The state doesn't lie on one person's disk there, but in a place for all, with a lock. Lab 9.1 shows it.
- A load balancer, a NAT gateway and public addresses cost money every hour, also when nobody comes.

You have an account of your own and want to see it there? Do that on your own computer, not in this VM: no real key belongs in here. Set up a budget alert first, take an image that exists there, and run `tofu destroy`
on the same evening. DevLab never asks you for that, and it never checks it.

## Tidy up

What was built from code also goes away with one command. Read what it wants to delete, then type `yes`:

```run
tofu destroy
```

```run
tofu state list; aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName' --output text
```

The first list is empty, and there is no `tea-waiter` any more. The code is still here. With `tofu apply` you would have the whole shop back in a minute or two.

Now switch to **Practice**: Acme's page needs its network, and it has to stay when a server goes.
