In Module 2 you installed PostgreSQL on a server, and from then on it was your work: updates, backups, a full disk at night. In the cloud you can order a
database that is already looked after. Here you learn it in a small tea shop of its own, so the real task stays untouched.

You will make a database, put something into it, take a snapshot, lose a table, and get it back without losing what came later. That last part is the one
that people get wrong when it is serious, so do it once while nothing is at stake.

**There is no real cloud here.** An emulator in this VM plays AWS. There is no account and no bill. Never type a real key into this VM.

Press **Run it** to try each command in the terminal. Stay in one terminal: it remembers some names for you.

## Who looks after the database?

A **managed database** is a database that the cloud runs for you. On AWS this service is called **RDS**. You say which program, how big and which password, and you
get an address. The server below it you never see: no SSH, no `apt`, no settings in `/etc`.

| Work | Your own server | RDS |
|---|---|---|
| Install, updates of the system | You | AWS |
| Backups every night | You | AWS, and you say for how many days |
| A broken disk | You, at 3 in the morning | AWS |
| Tables, users, slow queries | You | **You** |
| `DROP TABLE` in the wrong window | You | **You** |

The last two lines are the important ones. AWS keeps the database alive, and it does exactly what you tell it, also when that is a mistake.

One of them is called an **instance**. How many are there now?

```run
aws rds describe-db-instances --query 'DBInstances[].DBInstanceIdentifier'
```

## A door for some servers only

In lab 6.2 you wrote rules such as "port 22 from this address". For a database there is a better way. Its visitors are servers, they come and go, and their
addresses change. So the rule names no address but **another security group**: whoever is in that group may come in.

Two groups, one for the servers of the tea shop, one for its database:

```run
TEA_WEB=$(aws ec2 create-security-group --group-name tea-web --description "the tea shop's servers" --query GroupId --output text); echo $TEA_WEB
```

```run
TEA_GROUP=$(aws ec2 create-security-group --group-name tea-db --description "the tea shop's database" --query GroupId --output text); echo $TEA_GROUP
```

And the rule, in the group of the database. PostgreSQL listens on port 5432:

```run
aws ec2 authorize-security-group-ingress --group-id $TEA_GROUP --protocol tcp --port 5432 --source-group $TEA_WEB --query Return
```

```quiz
Tomorrow three more servers join the group `tea-web`. What has to change in the rule of the database?
- [x] Nothing
- [ ] Each new address needs its own rule
- [ ] The port
> The rule says "everybody in the group `tea-web`", and the new servers are in it.
```

## A password that nobody sees

A database needs a first user, the **master user**, with a password. Let the computer invent it:

```run
export TEA_PASSWORD=$(openssl rand -hex 12); echo ${#TEA_PASSWORD} characters
```

There is an option `--master-user-password`, but don't use it: a command line stands in the history of your shell, and while the command runs, every user of
the machine can see it in the list of processes. Better is a file that only you can read. This one has everything but two values:

```run
cat ~/practice/tea-db.json
```

`jq` fills them in. The password comes out of the environment (`env.TEA_PASSWORD`), so it isn't on this command line either:

```run
(umask 077 && jq --arg group $TEA_GROUP '.MasterUserPassword = env.TEA_PASSWORD | .VpcSecurityGroupIds = [$group]' ~/practice/tea-db.json > ~/practice/my-db.json) && ls -l ~/practice/my-db.json
```

| In the file | What it means |
|---|---|
| `DBInstanceIdentifier` | The name of the instance, for AWS |
| `DBName` | The name of the first database inside it, for `psql` and for your app |
| `DBInstanceClass` | How big the server below is. `db.t3.micro` is the smallest |
| `AllocatedStorage` | The disk, in GB |
| `PubliclyAccessible` | Has it an address on the internet? For an app in the cloud: no |
| `BackupRetentionPeriod` | For how many days AWS keeps the automatic backups |

## Making it

Most `aws` commands can read their options from such a file:

```run
aws rds create-db-instance --cli-input-json file://$HOME/practice/my-db.json --query 'DBInstance.[DBInstanceIdentifier,DBInstanceStatus]' --output text
```

The answer comes at once, but the database is still `creating`. `aws rds wait` waits until it is ready. It looks only every 30 seconds, so give it a head start:

```run
sleep 6; aws rds wait db-instance-available --db-instance-identifier tea-db; echo ready
```

Where is it? The address and the port together are called the **endpoint**. Keep both:

```run
read -r TEA_HOST TEA_PORT < <(aws rds describe-db-instances --db-instance-identifier tea-db --query 'DBInstances[0].Endpoint.[Address,Port]' --output text); echo $TEA_HOST $TEA_PORT
```

Never write such an address down as if it stayed for ever: ask for it. On the real AWS it is a long name, and the port is 5432. This emulator has its
databases on ports from 7001 on.

The file with the password has done its work:

```run
rm ~/practice/my-db.json
```

## In with psql

From here on it is the PostgreSQL that you know. `psql` takes the password from the variable `PGPASSWORD`:

```run
export PGPASSWORD=$TEA_PASSWORD; psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c 'select version()'
```

`-U tea` is the user, and the `tea` after it is the database. `-f` runs a file:

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -f ~/practice/tea.sql
```

Two tables are there now. `\d` shows how a table is built. Look at the end of the answer: the **primary key** makes sure that no tea is in the list twice.

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c '\d teas'
```

Did the security group just let you in? No. This emulator filters no traffic to a database, it only writes the rules down. On the real AWS this
`psql` would wait and give up, because this VM isn't in the group `tea-web`.

## What an app has to know

An app needs the same four things as `psql`: address, port, database and user, and the password. A Java app, such as Acme's shop, wants the first three
as one URL:

```run
echo "jdbc:postgresql://$TEA_HOST:$TEA_PORT/tea"
```

Where do you put them? Not into the image, and not into the user data of a launch template: everybody who may look at the template would read the password. A
simple good place is a small file in a **private bucket** of S3, AWS's store for files. The server gets it with its role when the app starts. You copy a
file there with `aws s3 cp`:

```run
echo TEA_NAME=tea > ~/practice/tea.env; aws s3 cp ~/practice/tea.env s3://acme-shop-settings/practice/tea.env
```

With `-` instead of a file, the content goes to the screen:

```run
aws s3 cp s3://acme-shop-settings/practice/tea.env -
```

An app that is already running doesn't notice a new file. It reads its settings when it starts. The clean way in the cloud: start a **new** server from the template,
as in lab 6.2, and terminate the old one.

```run
aws s3 rm s3://acme-shop-settings/practice/tea.env
```

```quiz
Why is it good for an app when its data is in a database outside of its server?
- [x] The server can be thrown away and replaced, and the data stays
- [ ] The app gets faster
- [ ] The app needs no password any more
> A server that has nothing of its own is easy to replace, to repair, and to have three times.
```

## A snapshot

A **snapshot** is a copy of the whole instance at one moment: all its databases, tables and rows. It has a name, and it stays until you delete it.

```run
aws rds create-db-snapshot --db-instance-identifier tea-db --db-snapshot-identifier tea-before --query 'DBSnapshot.Status' --output text
```

```run
aws rds describe-db-snapshots --query 'DBSnapshots[].[DBSnapshotIdentifier,DBInstanceIdentifier,Status,SnapshotCreateTime]' --output text
```

Life goes on. After the snapshot, a new guest comes in:

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c "insert into guests (name) values ('Timur')"
```

And then somebody is in the wrong window:

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c 'drop table teas'
```

There is no "undo". What now? The snapshot has the table `teas`. But it doesn't know Timur.

```quiz
You put the whole snapshot in the place of the database. What do you have then?
- [x] The teas are back, and Timur is gone
- [ ] The teas are back, and Timur is still there
- [ ] Nothing, a snapshot can't be restored
> A snapshot knows only its own moment. Everything after it would be lost: a second accident, this time made by you.
```

## A second database, next to the first one

On AWS a snapshot is never put **into** a database that is there. A restore always makes a **new** instance with a new name. That is good: the old one
keeps running, and nothing gets worse.

```run
aws rds restore-db-instance-from-db-snapshot --db-instance-identifier tea-copy --db-snapshot-identifier tea-before --vpc-security-group-ids $TEA_GROUP --query 'DBInstance.DBInstanceIdentifier' --output text
```

A copy gets the default security group and no protection, unless you say more. The user and the password are those of the snapshot. Its endpoint is its own:

```run
aws rds wait db-instance-available --db-instance-identifier tea-copy; read -r COPY_HOST COPY_PORT < <(aws rds describe-db-instances --db-instance-identifier tea-copy --query 'DBInstances[0].Endpoint.[Address,Port]' --output text); echo $COPY_HOST $COPY_PORT
```

The two have the same address here, and two ports. So look twice which one you are in. In the copy:

```run
psql -h $COPY_HOST -p $COPY_PORT -U tea tea -c 'select * from teas'
```

```run
psql -h $COPY_HOST -p $COPY_PORT -U tea tea -c 'select * from guests'
```

As expected: the teas, and no Timur.

## Only one table

Now bring over the one table, and nothing else. If you did lab 2.8, you know `pg_dump`: it writes a table into a file, with everything that belongs to it. Try it here:

```run
pg_dump -h $COPY_HOST -p $COPY_PORT -U tea tea -t teas | head -n 5
```

It refuses: `pg_dump` must not be older than the server, and this VM has version 16, the server 17. You meet that at work, too. But for one small table
`psql` is enough. Its command `\copy` writes the rows into a file here on your side:

```run
psql -h $COPY_HOST -p $COPY_PORT -U tea tea -c "\copy teas to '$HOME/practice/teas.csv' csv"
```

```run
cat ~/practice/teas.csv
```

These are rows, and nothing more. How the table is built isn't in the file. So the table comes first, and it is easy to forget something:

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c 'create table teas (name text, price integer)'
```

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c "\copy teas from '$HOME/practice/teas.csv' csv"
```

The rows are back. Is all well? Compare both tables, the new one and the one in the copy:

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c '\d teas'; psql -h $COPY_HOST -p $COPY_PORT -U tea tea -c '\d teas'
```

In the new one the primary key is missing, and `not null`, too. Nobody notices that today. In some weeks "green tea" is in the list twice, with two prices.
You can add a key later:

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c 'alter table teas add primary key (name)' -c 'alter table teas alter column price set not null'
```

And Timur?

```run
psql -h $TEA_HOST -p $TEA_PORT -U tea tea -c 'select * from guests'
```

Still there. That was the aim: what was lost is back, and what came later stayed.

```quiz
Why did the new table have no primary key at first?
- [x] The file has only the rows, and the `create table` didn't name a key
- [ ] A snapshot doesn't keep keys
- [ ] RDS doesn't know primary keys
> The copy has the key: a snapshot has everything. It got lost on the way over.
```

## Nobody deletes it by mistake

One command deletes an instance, and the automatic backups go with it. Against a tired moment there is a switch, the **deletion protection**:

```run
aws rds modify-db-instance --db-instance-identifier tea-db --deletion-protection --query 'DBInstance.DeletionProtection'
```

Try it. The option `--skip-final-snapshot` says that you want no last snapshot:

```run
aws rds delete-db-instance --db-instance-identifier tea-db --skip-final-snapshot
```

Refused. Whoever really wants to delete it has to switch the protection off first, and has a moment to think. It protects the instance, not what is in it:
`drop table` works as before. For that you have snapshots.

## When a data center goes dark

This step is only to read. This emulator takes the options, but there is nothing behind them.

| Name | What it does |
|---|---|
| Multi-AZ | A second instance in another availability zone gets every change at the same time. If the first one fails, it takes over in a minute or two, at the same address |
| Read replica | A copy that follows with a small delay. Apps read from it, so the first one has less to do |
| Point-in-time recovery | A restore to any second of the last days, out of the automatic backups. It makes a new instance, too |

Neither of the first two helps against `drop table`: it is copied to the other side at once, as every change is.

Careful with the third one **in this emulator**: `aws rds restore-db-instance-to-point-in-time` works, but it gives you a copy of *now*, whatever time you ask
for. What is lost in the database is lost in this copy, too. Here only a snapshot brings something back.

```quiz
On the real AWS, somebody drops a table at 11:20. What helps?
- [x] Point-in-time recovery to 11:19, into a new instance
- [ ] Multi-AZ
- [ ] A read replica
> High availability is for machines that fail. For people who make mistakes you need something that remembers yesterday.
```

## What is different in the real cloud

- A new or restored instance takes 5 to 15 minutes, not seconds.
- The security group really decides who gets in. You reach a database without a public address only from inside, for example through a server in the right group.
- When you delete an instance without `--skip-final-snapshot`, you have to name a last snapshot (`--final-db-snapshot-identifier`), and AWS makes it. This
  emulator takes the option and makes none, so never count on it here.
- You pay for every hour in which an instance exists, for its disk, and for snapshots. A forgotten copy costs as much as the original.

You have an account of your own and want to see it there? Do that on your own computer, not in this VM: no real key belongs in here. Set up a budget alert
first, take the smallest class, and delete the instances **and the snapshots** on the same day. DevLab never asks you for that, and it never checks it.

## Tidy up

The protection off, and both instances away:

```run
aws rds modify-db-instance --db-instance-identifier tea-db --no-deletion-protection --query 'DBInstance.DeletionProtection'
```

```run
for name in tea-db tea-copy; do aws rds delete-db-instance --db-instance-identifier $name --skip-final-snapshot --query 'DBInstance.DBInstanceStatus' --output text; done
```

A snapshot stays until somebody deletes it, also when its instance is gone:

```run
aws rds delete-db-snapshot --db-snapshot-identifier tea-before --query 'DBSnapshot.DBSnapshotIdentifier' --output text
```

The groups, first the one with the rule that names the other one:

```run
sleep 3; aws ec2 delete-security-group --group-id $TEA_GROUP --query Return; aws ec2 delete-security-group --group-id $TEA_WEB --query Return
```

And the password out of this terminal, so that `psql` doesn't take the wrong one later:

```run
unset PGPASSWORD TEA_PASSWORD; aws rds describe-db-instances --query 'DBInstances[].DBInstanceIdentifier'
```

Now switch to **Practice**: Acme's shop needs its database before Friday.
