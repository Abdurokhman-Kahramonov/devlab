# A managed database

Last week, Acme's shop got a new server. The sale went on, everybody was happy, and then the first customer called: "Where is my order?" Nobody
could find it. The shop had kept its orders **in the memory of the server**, and the old server was gone, with all of them.

On Friday the big sale begins. Until then the orders need a safe place. Nodira doesn't want to look after one more server, so it will be a
**managed database**: AWS runs PostgreSQL for you (the service is called **RDS**), keeps it alive and makes the backups. She has written the names and
a password into `~/shop/db.env`. And she says: "Take a snapshot before Friday. You never know." (A **snapshot** is a copy of the whole database at one
moment.)

**There is no real cloud here.** An emulator in this VM plays AWS: no account, no card, no bill. Never type a real key into this VM.

## What is there

| Thing | What it is |
|---|---|
| `shop-1` | The shop's server. Its address answers on port 8080, for example `/api/products` and `/api/orders` |
| The launch template `shop` | Every new server from it starts the shop by itself |
| `s3://acme-shop-settings/shop.env` | The settings. Every server reads them from this private bucket, **only when its shop starts** |
| `~/shop/shop.env` | Your copy of these settings |
| `~/shop/db.env` | The names and the password for the new database |
| `~/shop/vouchers.sql` | The vouchers for the sale. Load it with `psql`, when the shop has already started with the database once |
| `~/friday.sh` | Friday. Something goes wrong on it, and it comes only once |

You are the user `builder`. You may do everything with databases and servers, and read and write the settings. To look into a server: `ssh <its address>`.
The shop's log is `/var/log/shop.log` there.

## Your task

1. Make the PostgreSQL database `acme-shop`, with the names, the user and the password from `~/shop/db.env`. The smallest class, `db.t3.micro`, is enough.
   It has no address on the internet, and a security group of its own: only servers of the group `shop-web` may come in, on port 5432.
2. Let the shop use it: new settings in the bucket, and then a **new** server `shop-1` from the template. The old one goes. The password never gets
   into the template.
3. Load `~/shop/vouchers.sql` into the database. Then take the snapshot `before-friday`.
4. Run `~/friday.sh`, and read what happened.
5. Bring the table `vouchers` back, as it was. The orders that came in on Friday have to stay: the customers have paid.
6. Take care that nobody can delete `acme-shop` by mistake.

## Done when

- The database `acme-shop` runs, and the password from `~/shop/db.env` opens it.
- An order that the check makes at `shop-1` is still there on a new server, which the check starts from the template.
- The check can restore the snapshot `before-friday`, and all vouchers are in it.
- The table `vouchers` is back in `acme-shop`, with all its rows, and `code` is its primary key again.
- The three orders of Friday are still in `acme-shop`.
- `acme-shop` is protected, and the cloud refuses to delete such a database. (The check tries that with a copy of its own, never with your database.)
- Only the group `shop-web` may go to the database, and it has no address on the internet. *As written:* the check reads this, see below.
- No password and no AWS key is in the user data: not in the template, in no version of it, and not in that of `shop-1`. And nobody gets the settings out
  of S3 without a key.

The check needs half a minute, up to three minutes when something is wrong, and longer when the emulator doesn't answer. It starts a server
and a database of its own, and takes both away again. Into `acme-shop` it writes one product and one order, and removes them afterwards, so the
next order numbers jump. Everything that it makes is called `devlab-check-…` or has the tag `devlab-check`. Use neither yourself: the check
deletes what has them.

## What is different in the real cloud

- **The security group works there.** This emulator filters no traffic to a database, so your `psql` gets in from this VM. On the real AWS it would wait and
  then give up: this VM isn't in the group `shop-web`. People go through a server in the right group then.
- **The address.** A real database has a name such as `acme-shop.c9akciq32.us-east-1.rds.amazonaws.com`, and port 5432. Here it is an IP address with a port
  from 7001 on. In the rule of the security group you write 5432 all the same: a rule for 7001 would help nobody there.
- **Time.** A new or a restored database takes 5 to 15 minutes there. Here it takes some seconds.
- **The last snapshot.** When you delete a database, AWS can make a final snapshot (`--final-db-snapshot-identifier`). This emulator takes the option and
  makes **none**. It also always runs PostgreSQL 17, whatever version you ask for.
- **Other engines.** Only PostgreSQL is in this VM already. For `--engine mysql` or `mariadb` the emulator first downloads the engine from the internet, some
  hundred MB. The lab doesn't need them.
- **Point-in-time recovery** is a restore to any second of the last days, out of the automatic backups. On the real AWS it would have been the better tool on
  Friday. This emulator has the command, but it gives you a copy of **now**, whatever time you ask for. So here only your snapshot helps.
- **Not here, only to read:** *Multi-AZ*, a second database in another data center that takes over when the first one fails. And AWS can keep the password for
  you in its Secrets Manager (`ManageMasterUserPassword`), so that no person has to know it.
- **The bill.** A database costs money every hour, also when nobody uses it, and a restored copy costs the same again.
