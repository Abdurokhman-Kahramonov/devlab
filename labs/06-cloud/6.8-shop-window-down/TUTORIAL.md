This is a boss lab: almost no new commands, but a real outage. This short lesson is about **how** to look, so that you don't guess. You learn it on the tea shop, in a folder and a network of
its own. The broken shop window stays untouched.

**There is no real cloud here.** An emulator in this VM plays AWS. There is no account and no bill. Never type a real key into this VM.

Press **Run it** to try each command in the terminal. Stay in one terminal: it remembers the folder, and some short commands that you make.

## From the outside to the inside

A page in the cloud is a chain. A visitor sees only that it is broken, not where:

```
 visitor -> load balancer -> target group -> server -> app -> settings (with the role)
```

Whoever begins in the middle often repairs something that was well. So go along the chain, and at each station ask one question:

| Station | Question | Command |
|---|---|---|
| Load balancer | What does it answer? | `curl -i` |
| Target group | Who is in it, on which port, and is he healthy? | `aws elbv2 describe-target-health` |
| Server | Does something listen on this port? | `ssh`, then `ss -tlnp` |
| Log | Did the start get to its end? | `/var/log/cloud-init-output.log`, and the log of the app |
| Right | May the server do what it wants to do? | the policy of its role |

And two rules: **change one thing, then look again.** And **write down** what you saw.

## See it healthy first

You can only recognise what is sick when you know how it looks when it is well. Build the tea shop:

```run
cd ~/practice/tea && tofu init >/dev/null && tofu apply -auto-approve | tail -n 6
```

The server gets its tea of the day from a bucket. Put one there, and wait until the shop opens:

```run
echo TEA=mint-tea | aws s3 cp - s3://tea-recipes/today.env; url=$(tofu output -raw url); for i in $(seq 60); do curl -fs -m 2 "$url" && break; sleep 1; done
```

`Hello from go-hello mint-tea on …`: the whole chain works. Now look at each station.

## Stations 1 and 2: the load balancer and its list

```run
curl -si -m 5 "$url" | head -n 1
```

`200`. The numbers that begin with 5 come from the load balancer itself, when something behind it is wrong:

| Answer | It means |
|---|---|
| 503 | The list is empty: there is no server to ask |
| 502 | It has asked a server, and there was no proper answer. Often nobody listens on this port |
| 504 | A server took too long |

Now its list. The target group knows each server, the port on which it is asked, and how it is:

```run
health() { aws elbv2 describe-target-health --target-group-arn "$(tofu output -raw list)" --query 'TargetHealthDescriptions[].[Target.Id,Target.Port,TargetHealth.State]' --output text; }; health
```

`8080` and `healthy`. (If it still says something else, wait some seconds and ask again.)

```quiz
The load balancer says 502. Which place can you leave out for now?
- [x] The listener on port 80
- [ ] The port of the target group
- [ ] The app on the server
> Whoever gets a 502 has got through the door. The problem is behind it.
```

## Station 3: the server

The Auto Scaling group knows its server, and the server has an address. This makes a short command `kitchen` that prints it:

```run
kitchen() { aws ec2 describe-instances --instance-ids "$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names tea-kitchen --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)" --query 'Reservations[0].Instances[0].PublicIpAddress' --output text; }; kitchen
```

Who listens there, and does the app answer when you ask it directly, past the load balancer?

```run
ssh "$(kitchen)" 'ss -tlnp; curl -s http://localhost:8080'
```

One line says `:8080`. That is the port to which the target group sends, so these two fit together. (On the real AWS the security group of the kitchen would need a rule for SSH from your address. Here nothing stops you.)

## Station 4: the logs

A new server leaves two traces. What the user data said, and what the app says:

```run
ssh "$(kitchen)" 'cat /var/log/cloud-init-output.log; echo ---; cat /var/log/tea.log'
```

`The kitchen is ready.` is the last line of the script `tea.sh`, so the start got to its end. That matters: a script with `set -e` stops at the first error, and everything below it never happens. **The last line of a log tells you how
far it got.** In the second log there can be some lines from the time before you put the recipe into the bucket.

## Station 5: the right

The server has a role, and no key. It may read one file and nothing else:

```run
ssh "$(kitchen)" 's3get tea-recipes/today.env; s3get tea-recipes/secret-mix.txt'
```

The first one comes, the second one doesn't: `403`. This number doesn't say "the file is broken". It says "this role may not do that". What it may do stands in its policy:

```run
aws iam get-role-policy --role-name tea-kitchen --policy-name read-today --query PolicyDocument
```

`Resource` names one place, letter for letter. When a file moves, nobody tells the policy.

```quiz
A program gets a 403 for a file that you can read yourself. What do you look at first?
- [ ] Whether the file is damaged
- [x] Which role the program has, and what this role may read
- [ ] Whether the network works
> There was an answer, so the network works. You and the program are two different people for AWS.
```

## Now something breaks

Somebody stops the app on the server:

```run
ssh "$(kitchen)" 'kill "$(pidof go-hello)"'; sleep 12; curl -si -m 5 "$url" | head -n 1; health
```

The first station shows an error, the second one a sick server. The third?

```run
ssh "$(kitchen)" 'ss -tln | grep 8080 || echo "nobody listens on 8080"'
```

Found. You could start the app by hand now. But then you would have a server that nobody can build a second time. In the cloud you do something else: take it away. The group makes a new one, just as the code says:

```run
aws ec2 terminate-instances --instance-ids "$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names tea-kitchen --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)" >/dev/null; sleep 10; for i in $(seq 60); do curl -fs -m 2 "$url" && break; sleep 1; done
```

## A fault that sleeps

Somebody tidies up in the account, by hand, and deletes a policy that "nobody needs":

```run
aws iam delete-role-policy --role-name tea-kitchen --policy-name read-today; curl -s -m 5 "$url"
```

The tea shop goes on! The server has read its recipe long ago. Such a fault sleeps until the next new server comes, perhaps on a Sunday night. Wake it up:

```run
aws ec2 terminate-instances --instance-ids "$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names tea-kitchen --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text)" >/dev/null; sleep 40; curl -si -m 5 "$url" | head -n 1; health
```

There is a new server, and nobody gets tea. Station 3 and 4 in one step:

```run
ssh "$(kitchen)" 'ss -tln | grep 8080 || echo "nobody listens on 8080"; tail -n 1 /var/log/cloud-init-output.log; tail -n 2 /var/log/tea.log'
```

The start got to its end, but the app waits for its recipe, and the answer is `403`. So it is the right. And who has changed it? The code still knows how it should be:

```run
tofu plan -no-color | grep -E '^  #|^Plan:'
```

**`tofu plan` compares the code with the cloud, and you have changed nothing in the code. So what stands there now was done by hand.** That makes it a good first question in every outage, also for things that no visitor
ever sees. Bring it back:

```run
tofu apply -auto-approve | tail -n 1; for i in $(seq 60); do curl -fs -m 2 "$url" && break; sleep 1; done
```

This time no new server was needed: the app asks for its settings every few seconds, and now it gets them.

```quiz
You have repaired the page by hand on both servers, and it works. Why isn't the outage over?
- [x] The next new server doesn't know what you did
- [ ] The load balancer needs a restart
- [ ] It is over
> Take one server away and see whether the page survives. That is the honest test.
```

## The postmortem

A **postmortem** isn't about who is guilty. It is there so that the same thing doesn't happen twice. Some lines are enough:

- What did the visitors see, and for how long?
- What was broken, one line for each thing, and where could you see it?
- What did you change?
- What would have prevented it, or shown it earlier?

And one question is always part of it: **is a door still open that somebody opened in a hurry?** A rule "only for tonight", a key that was sent to somebody. These don't make a page go down, so nobody misses them.

## What is different in the real cloud

- The load balancer and the target group there look for a minute or two before they call a server healthy.
- Security groups really decide there. A wrong one looks like a server that doesn't answer: a `504`, and the server itself is fine.
- CloudTrail keeps a list of all changes there: who, when, with which key. Here you have only the plan, and what people tell you.

## Tidy up

A bucket can only be deleted when it is empty:

```run
aws s3 rm s3://tea-recipes --recursive; tofu destroy -auto-approve -no-color | tail -n 1
```

Now switch to **Practice**. Acme's shop window is waiting, and the chain is the same.
