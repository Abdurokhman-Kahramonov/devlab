In lab 1.3 you had users, groups and rights on **one** machine. In the cloud, the same idea covers everything a company has:
servers, files, databases, and the bill. Here you learn it in a small tea shop of its own, so the real task stays untouched.

You will make a user and a group, read a policy line by line, try what is forbidden, and take on a role with a second factor.

**There is no real cloud here.** An emulator in this VM plays AWS. The commands and the answers are the same, but there is no account and no
bill. Never type a real key into this VM.

Press **Run it** to try each command in the terminal.

## An account, and its root

An **account** is the box that a company's things are in: its machines, files, users and its bill. Whoever opens the account is the **root user**. Root may do
everything in the account, and no policy of a user or a group limits it.

Your terminal has a root key, under the name `root`. Such a named key is a **profile**. Say that you want to use it in this terminal:

```run
export AWS_PROFILE=root
```

Who am I?

```run
aws sts get-caller-identity
```

`Arn` is the full name of somebody or something in AWS: `arn:aws:iam::<number of the account>:<what>`. Yours ends in `root`. Remember this command: it is the first
question whenever an answer surprises you.

Root is for the first day: make the first user, switch on the second factor, lock root away. Who works as root every day has no
protection against his own mistakes, and nobody sees **who** has done something: everybody is "root".

```quiz
Five people use the root key. One of them deletes a bucket. What does AWS know?
- [ ] Which of the five it was
- [x] Only that it was root
- [ ] Nothing at all
> AWS writes down whose key was used. When everybody has the same one, that says nothing.
```

## A user, and nothing else

The tea shop has a bucket with recipes. Make it, and put two files into it:

```run
aws s3 mb s3://tea-recipes && echo "green tea: 80 degrees" | aws s3 cp - s3://tea-recipes/green.txt && echo "a pinch of cardamom" | aws s3 cp - s3://tea-recipes/secret/chai.txt
```

`s3 mb` means "make bucket". Lena works here now. She gets a **user**:

```run
aws iam create-user --user-name tea-lena
```

A user alone can't log in with a command. For that it needs an **access key**: an ID (like a name) and a secret (like a password).

```run
aws iam create-access-key --user-name tea-lena
```

Look well at `SecretAccessKey`: AWS shows it **only this once**. Put both into a profile of its own. The next command asks four questions: copy the ID and
the secret from above, type `us-east-1` for the region, and just press Enter at the last one.

```run
aws configure --profile tea-lena
```

Is it right? With `--profile` you are somebody else for one command:

```run
aws --profile tea-lena sts get-caller-identity
```

Now Lena wants to read a recipe:

```run
aws --profile tea-lena s3 cp s3://tea-recipes/green.txt -
```

Refused. (S3 often says only `403` and `Forbidden`, other parts of AWS say `AccessDenied` and name the missing right.) A new user has **no rights at all**. Nobody has forbidden anything; nobody has allowed it. That is the beginning for everybody but
root.

## A policy, line by line

Rights are written in a **policy**, a piece of JSON. This one is ready for you:

```run
cat ~/practice/read-recipes.json
```

| Line | Meaning |
|---|---|
| `Version` | The version of the language. Always this date; it isn't the day of writing |
| `Statement` | A list. Each entry is one rule |
| `Effect` | `Allow` or `Deny` |
| `Action` | What may be done: the service, a colon, and the action. `s3:GetObject` reads a file |
| `Resource` | On what, as an ARN |

Why two rules? Because these are two different things. `s3:ListBucket` is a question to the **bucket**, `arn:aws:s3:::tea-recipes`. `s3:GetObject` is about the
**files in it**, and they have `/*` at the end. If you mix them up, nothing works, and nobody tells you why. This is the most common
mistake with S3.

A star means "any". `s3:*` is every action of S3, also deleting. And `"Action": "*", "Resource": "*"` is everything: a second root.

```quiz
A policy allows `s3:GetObject` on `arn:aws:s3:::tea-recipes`. Can the user read `green.txt`?
- [ ] Yes
- [x] No, there is no `/*` at the end
- [ ] Only the first file
> The ARN without `/*` is the bucket. The files are `arn:aws:s3:::tea-recipes/…`.
```

## Rights belong to groups

Tomorrow comes Omar, and next week somebody else. So don't give the policy to Lena, but to a **group**, and put Lena into it:

```run
aws iam create-group --group-name tea-staff && aws iam put-group-policy --group-name tea-staff --policy-name read-recipes --policy-document file://$HOME/practice/read-recipes.json
```

`file://` means: take the text from this file. A policy that is written right into a group, as here, is called **inline**. A policy can also be a thing of
its own (`create-policy`) that you attach to many groups: a **managed** one. AWS brings hundreds of them along.

```run
aws iam add-user-to-group --group-name tea-staff --user-name tea-lena
```

Again, as Lena:

```run
aws --profile tea-lena s3 ls s3://tea-recipes && aws --profile tea-lena s3 cp s3://tea-recipes/green.txt -
```

And writing?

```run
echo "water" | aws --profile tea-lena s3 cp - s3://tea-recipes/green.txt
```

`AccessDenied`. Good: always try both, what must work **and** what must not.

## "Not allowed" and "forbidden"

There are two ways to be refused. *Not allowed*: no policy says `Allow`. That is what you have seen until now. *Forbidden*: a policy says `Deny`.
The recipe in `secret/` is for the boss only:

```run
aws --profile tea-lena s3 cp s3://tea-recipes/secret/chai.txt -
```

Lena can read it, because `tea-recipes/*` is every file. So a second policy for the group:

```run
cat ~/practice/no-secrets.json && aws iam put-group-policy --group-name tea-staff --policy-name no-secrets --policy-document file://$HOME/practice/no-secrets.json
```

```run
aws --profile tea-lena s3 cp s3://tea-recipes/secret/chai.txt -
```

Refused. The rule is short, and it holds for all of AWS:

1. Is there a `Deny` that fits? Refused, whatever else is written.
2. Is there an `Allow` that fits? Allowed.
3. Neither? Refused.

```quiz
Lena is in two groups. One allows `s3:*` on everything, the other one denies `s3:DeleteObject` on everything. Can she delete a file?
- [ ] Yes, the first group allows it
- [x] No
- [ ] It depends on which group she got first
> A Deny always wins. There is no order.
```

## A second factor

Keys leak: in a commit, a log, a chat, a lost laptop. With a **second factor** (MFA), the key alone isn't enough. A phone and AWS share a secret, the
**seed**, and both compute a new six-digit code from it every 30 seconds.

Here is no phone, so the program `oathtool` plays it, and the seed lies in a file. (Never do that in real life: beside the key, the seed is no second factor.)

```run
aws iam create-virtual-mfa-device --virtual-mfa-device-name tea-lena --bootstrap-method Base32StringSeed --outfile ~/practice/seed && chmod 600 ~/practice/seed
```

The answer has the device's `SerialNumber`, an ARN that ends in `mfa/tea-lena`. The code of now:

```run
oathtool --totp -b @$HOME/practice/seed
```

The device belongs to nobody yet. To give it to Lena, AWS wants to see two codes **in a row**: the one of 30 seconds ago, and the one of now. So it knows that your clock is
right:

```run
aws iam enable-mfa-device --user-name tea-lena --serial-number arn:aws:iam::000000000000:mfa/tea-lena --authentication-code1 $(oathtool --totp -b -N '30 seconds ago' @$HOME/practice/seed) --authentication-code2 $(oathtool --totp -b @$HOME/practice/seed)
```

No answer is a good answer. This shows it:

```run
aws iam list-mfa-devices --user-name tea-lena
```

But nothing asks for the code yet: Lena's key works as before. The rule that asks comes next.

## A role: rights for a while

Baking is dangerous: who bakes writes into the bucket `tea-oven`. Lena shall have this right only when she needs it. For that there are **roles**. A role
has rights like a user, but no key of its own. Somebody **takes it on** (`AssumeRole`) and gets keys that end by themselves, after one hour.

A role has **two** policies. The first one says **who** may take it on, the **trust policy**:

```run
cat ~/practice/who-may-bake.json
```

New are `Principal`, the one who may, and `Condition`: only if a second factor was given.

`Principal` is the line to be careful with. `user/tea-lena` is one user. `arn:aws:iam::000000000000:root` looks like the root user, but it means **the whole
account**: everybody whose own policy allows it. And `"*"` is everybody in the world.

```run
aws iam create-role --role-name tea-baker --assume-role-policy-document file://$HOME/practice/who-may-bake.json
```

The second policy says **what** the role may do:

```run
aws s3 mb s3://tea-oven && cat ~/practice/bake.json && aws iam put-role-policy --role-name tea-baker --policy-name bake --policy-document file://$HOME/practice/bake.json
```

Can Lena bake with her key alone?

```run
echo "cake" | aws --profile tea-lena s3 cp - s3://tea-oven/cake.txt
```

```run
aws --profile tea-lena sts assume-role --role-arn arn:aws:iam::000000000000:role/tea-baker --role-session-name lena
```

Neither. The right belongs to the role, and the role wants a code.

## Taking the role on

You could give `assume-role` a code and copy three long keys. A profile does it for you. It has no keys of its own, only the way to them:

```run
aws configure set role_arn arn:aws:iam::000000000000:role/tea-baker --profile tea-baker && aws configure set source_profile tea-lena --profile tea-baker && aws configure set mfa_serial arn:aws:iam::000000000000:mfa/tea-lena --profile tea-baker
```

| Setting | Meaning |
|---|---|
| `role_arn` | Which role |
| `source_profile` | Whose key asks for it |
| `mfa_serial` | Whose second factor. Then `aws` asks you for the code |

A code first. Each one works **once**, and the last one may be used up already, so the command waits for a fresh one:

```run
sleep $((31 - $(date +%s) % 30)); oathtool --totp -b @$HOME/practice/seed
```

Now bake. `aws` asks for the code. Type it in (you don't see it) and press Enter:

```run
echo "cake" > ~/practice/cake.txt; aws --profile tea-baker s3 cp ~/practice/cake.txt s3://tea-oven/cake.txt
```

Did it say `AccessDenied`? Then the code was too old. Take a new one.

```run
aws --profile tea-baker sts get-caller-identity
```

You are `assumed-role/tea-baker/…` now. And what about Lena's own right to read the recipes?

```run
aws --profile tea-baker s3 cp s3://tea-recipes/green.txt -
```

Refused! A role doesn't add rights to yours: for this command you **are** the baker, and he can't read recipes.

```quiz
Why did the last two commands not ask for a code?
- [ ] The second factor is needed only once in a life
- [x] `aws` has kept the role's keys, and they are good for an hour
- [ ] The role allows it without a code
> They are in `~/.aws/cli/cache`.
```

This is worth remembering, because it can fool you: when you change the trust policy and try again, `aws` uses the **old** keys, and "refused" looks
like "allowed". Before such a test:

```run
rm -rf ~/.aws/cli/cache
```

## A key that has leaked

Suppose Lena's key was in a commit. What do you do **first**? Not clean up the commit: robots have read it already. First the key has to die:

```run
aws iam list-access-keys --user-name tea-lena
```

A user can have **two** keys, so that you can change them without a break: make a new one, change the programs, switch off the old one. So always look at the whole
list. An old second key is easily forgotten.

`Inactive` switches a key off, and you can still go back. Take the ID out of the list, for all of them:

```run
for key in $(aws iam list-access-keys --user-name tea-lena --query 'AccessKeyMetadata[].AccessKeyId' --output text); do aws iam update-access-key --user-name tea-lena --access-key-id $key --status Inactive; done
```

```run
aws --profile tea-lena s3 ls s3://tea-recipes
```

Another message this time: not "you may not", but "I don't know this key". So the message tells you where to look: `AccessDenied` is about rights,
`InvalidAccessKeyId` and `InvalidClientTokenId` are about the key.

On the real AWS, switching the key off isn't all. Whoever had the key may have made temporary keys with it. They live on until they expire, so also take
away the user's rights, and look for new users and keys. Temporary keys of a role that somebody took on with it
keep the role's rights: for these, revoke the role's sessions (in the console: the role, the tab "Revoke sessions").

When nobody complains for some days, `delete-access-key` deletes it for good. And ask what this user may do at all: a dead key of a user with all rights is one command away
from a new one.

```quiz
A key leaked an hour ago. You have deleted the commit and pushed again. Are you safe?
- [ ] Yes, nobody can see it any more
- [x] No, the key still works
- [ ] Yes, if the repository is private now
> Whoever has copied it can use it until it is switched off, and temporary keys made with it even longer.
```

## Clean up

A user can be deleted only when nothing hangs on it any more:

```run
for key in $(aws iam list-access-keys --user-name tea-lena --query 'AccessKeyMetadata[].AccessKeyId' --output text); do aws iam delete-access-key --user-name tea-lena --access-key-id $key; done; aws iam deactivate-mfa-device --user-name tea-lena --serial-number arn:aws:iam::000000000000:mfa/tea-lena; aws iam delete-virtual-mfa-device --serial-number arn:aws:iam::000000000000:mfa/tea-lena; aws iam remove-user-from-group --user-name tea-lena --group-name tea-staff; aws iam delete-user --user-name tea-lena
```

```run
aws iam delete-role-policy --role-name tea-baker --policy-name bake; aws iam delete-role --role-name tea-baker; aws iam delete-group-policy --group-name tea-staff --policy-name read-recipes; aws iam delete-group-policy --group-name tea-staff --policy-name no-secrets; aws iam delete-group --group-name tea-staff; aws s3 rb --force s3://tea-recipes; aws s3 rb --force s3://tea-oven; rm -f ~/practice/seed ~/practice/cake.txt
```

The policies in `~/practice` stay: you can copy them for the task. The two profiles stay in `~/.aws` as well, without any use, and they do no harm.

## What is different in the real cloud

- **AWS needs some seconds** until a change of rights works everywhere. Here it works at once.
- **Somebody can check your policies there.** The web console warns about a wrong action name. With `aws iam put-…-policy` you have to ask:
  `aws accessanalyzer validate-policy`. Here nobody warns you.
- **People get no keys that never end.** They log in at one place (IAM Identity Center) and get keys for some hours. Programs on a server get a role:
  you will see that in the next labs.
- **There is a bill.** That is why a **budget alert** is the first thing to switch on in a new account, before the first machine: in the console under *Billing → Budgets* you name a sum, for example
  5 dollars a month, and your address. When the sum is reached, a mail comes. It is only a mail: it stops nothing. This emulator has no costs, so there is
  nothing to try here.

If you have an account of your own (you don't need one for this course): give the root user a second factor today, and look whether it has an access
key. If so, delete it. Both cost nothing.

Now switch to **Practice**: at Acme, everybody is root.
