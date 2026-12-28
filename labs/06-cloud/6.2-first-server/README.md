# The first server

Two years ago, Timur set up a server for Acme's web page, by hand. This night it died. Nobody knows what he did to it. Only a file with
his notes is left, `~/old-server/start.sh`, and in it are a key and a password that everybody has seen by now. (Nodira has already
switched both of them off.)

Nodira wants the page back. And she wants it never to be like this again: a new server has to come up **without a hand**, as often as
somebody asks for one.

> **There is no real cloud here.** An emulator inside this VM plays AWS: same commands, no account, no bill. **Never type a real key
> into this VM.**

| | |
|---|---|
| You | The user `builder`: may do everything with EC2, and nothing else. `aws` knows your key already |
| `~/old-server/start.sh` | Timur's notes. The app needs `PORT` and `APP_VERSION`, and nothing else in it |
| Image | `ami-devlab`: Ubuntu 24.04 with the app at `/opt/go-hello` |
| Type | `t3.micro`, the smallest one here |
| Server `office` | The only server that may reach the others over SSH: `ssh office` |
| Server `visitor` | Somebody else's. You may use it to try what others can do: `ssh visitor` |

**EC2** is the part of AWS with the servers; one server is an **instance**. An **image** (AMI) is the disk that it starts with. A **security group** is
a firewall around servers: a list of what may come in. **User data** is a script that a new server runs once, at its first start. A
**launch template** has all of that written down, so that everybody can start the same server.

## Your task
1. **A key pair** of your own. Its private part is in the file `~/.ssh/web-key`: only you can read it, and it has no passphrase.
2. **A security group** for the web servers: port 8080 for everybody, SSH (port 22) only for the server `office`. Best name office's
   **group** in the rule and not its address: a new `office` would have another address.
3. **A launch template `web`** with the image, the type, your key pair, your security group (by its ID, in `SecurityGroupIds`), and user data that starts the app.
4. **One server `web-1`** from this template. The name is its tag `Name`.

Fixed are the names `web` (the template), `web-1` and `~/.ssh/web-key`. What you call the group and the key pair is up to you.

## Done when
**The servers**
- `web-1` runs, and its app answers with the word from `APP_VERSION`: `Hello from go-hello word-… on …`.
- A new server from the template `web` does the same, without anybody logging in. The check can't see where `web-1` came from, so it starts a server from the template
  itself, and removes it. As everybody who asks for no version, it gets the template's **default** version.

**Who reaches them** (tried with `web-1` and with the new one)
- Everybody can reach port 8080.
- From `office`, SSH is open, and your key `~/.ssh/web-key` opens it.
- From `visitor`, SSH is closed.
- Nothing else is open: no other port, and port 22 for nobody else, also not for this VM. The check tries some ways and reads all the
  rules of the servers' groups.

**The old secrets**
- No key and no password is in the user data: not in any version of the template, and not in web-1's.

(The check takes **about 25 seconds**, and a little over a minute when an app doesn't answer. The server it starts has the tag `devlab-check`. It logs in to your servers with your key, coming from
`office`, and does nothing there.)

## Try it like this
```bash
aws ec2 describe-instances --query 'Reservations[].Instances[].[Tags[?Key==`Name`]|[0].Value,PublicIpAddress,State.Name]' --output table
curl -m 3 http://ADDRESS:8080                      # from here
ssh visitor curl -s -m 3 telnet://ADDRESS:22       # says "SSH-2.0-…" when port 22 is open for visitor, and nothing when it's closed
ssh -J office -i ~/.ssh/web-key ADDRESS            # to a web server, over office
```

When this VM restarts, the servers may get other addresses. Then look again with the first command.

## Commands you'll use
`aws ec2 create-key-pair`, `create-security-group`, `authorize-security-group-ingress`, `describe-security-groups`,
`create-launch-template`, `create-launch-template-version`, `modify-launch-template`, `delete-launch-template-versions`, `run-instances`, `describe-instances`,
`terminate-instances`, `base64`, `ssh`, `curl`.

`aws ec2 <command> help` explains each of them. Press `q` to leave the help.

## Good to know: what is different in the real cloud
- **Works here as there:** templates and their versions, user data at the first start, key pairs, the metadata address, and security groups. They
  really filter, and the check tries it.
- **Here a server is a container,** not a virtual machine. So it starts in 3 seconds; on AWS, give it some minutes. The script in the user data runs in the same way, but there
  is no `systemd` here. So the app's start is in `/etc/rc.local`, which runs at every start. On a real Ubuntu that file works too, but a systemd
  service is better: it can also start the app again after a crash.
- **Private and public addresses.** Here a server answers only at its **public** address, also when another server asks. On AWS, a rule that names a
  group counts only for the **private** addresses of its servers. So there you go from `office` to web's private address (172.31.…).
- **The name you log in with** is `root` here. On AWS it is `ubuntu` on Ubuntu and `ec2-user` on Amazon Linux.
- **The template needs the group's ID here.** AWS also takes the group's name (`SecurityGroups`) in the network that every account has at the beginning; the emulator doesn't
  read that and takes the group `default`.
- **AWS notices more mistakes:** an image or a key pair that doesn't exist, or the same rule twice. The emulator says nothing. And when you take away a rule
  that isn't there, both say `true`, but AWS also lists it under `UnknownIpPermissions` (in the default network; in another one it is an error).
- **One list is wrong here:** `describe-security-group-rules` goes on showing a rule that you have taken away. What counts is in `describe-security-groups`.
- **AWS remembers the template:** a server that came from one has the tag `aws:ec2launchtemplate:id`. Here it hasn't.
- **`ssh` asks there** at the first connection whether you know this server ("The authenticity of host … can't be established"). This lab has switched the question
  off, because its servers are new all the time. At work, leave it on, and compare the fingerprint with the one in the server's log (`aws ec2 get-console-output`).
- **Not here: rights for servers.** A server gets them through a role, and that is the next lab. In the emulator, a server without a role has the root's keys in
  its environment. On AWS it has none.
- **Not here: the bill.** On AWS a running server costs money every second, also when nobody uses it. A stopped one costs nothing, but its
  disk still does.
