Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

In this lesson you learn how attackers think about a web application: which kinds of holes there
are (the **OWASP Top 10**), and how five of them work. You try each idea on something harmless
first; in **Practice** you use it against **OWASP Juice Shop**, a shop that is broken on purpose.

## Meet the target

Juice Shop runs on **sec**, on port 3000. Open it with the **Open Juice Shop** button and look
around: products, reviews, a login page, a basket. The page in your browser gets everything from
the shop's **API**: addresses that answer with data (JSON) instead of pages. You can ask them
yourself from the terminal:

```run
curl -s http://sec:3000/api/Products | jq '.data[0] | {id, name, price}'
```

In the browser, press **F12** and open the **Network** tab: it shows every such request while you
click. An attacker reads this list first, because everything in it can also be sent by hand, with
other values.

```quiz
The page only shows you a button for your own basket. Does that stop you from asking for another one?
- [ ] Yes, without a button there is no request
- [x] No, anyone can send the request by hand with another number
> The browser belongs to the user. Only the server can refuse something.
```

## The OWASP Top 10

**OWASP** is an open community for application security. Its Top 10 names the most important kinds
of risk; the newest edition is from 2025:

| Category (2025) | What it means |
|---|---|
| A01 Broken Access Control | you can see or do things that aren't yours |
| A02 Security Misconfiguration | unsafe settings: open folders, debug pages, default accounts |
| A03 Software Supply Chain Failures | a library, image or build tool brings the hole in |
| A04 Cryptographic Failures | data not encrypted, or encrypted badly |
| A05 Injection | input becomes part of a command or a query |
| A06 Insecure Design | the plan itself was unsafe, however well it was built |
| A07 Authentication Failures | the login can be guessed or passed by |
| A08 Software or Data Integrity Failures | code or data is trusted without checking where it came from |
| A09 Security Logging and Alerting Failures | nobody notices the attack |
| A10 Mishandling of Exceptional Conditions | errors are handled badly: they leak details or leave doors open |

Older lists and tools use other names. Juice Shop says "Broken Authentication" for A07, for example,
and "Sensitive Data Exposure" for things that belong to several categories today.

## Injection

A program often builds a database query (in the language **SQL**) out of text and what the user
typed. Here is a tiny login with a database that lives only in this one command. It looks for a
user with the name `ann`:

```run
python3 -c 'import sqlite3,sys; d=sqlite3.connect(":memory:"); d.execute("create table users(name)"); d.executemany("insert into users values(?)",[("ann",),("bob",)]); q="select name from users where name = \x27"+sys.argv[1]+"\x27"; print(q); print(d.execute(q).fetchall())' "ann"
```

The first line is the query, the second what it found. The name you gave stands between two `'`.
Now give a "name" that has a `'` in it:

```run
python3 -c 'import sqlite3,sys; d=sqlite3.connect(":memory:"); d.execute("create table users(name)"); d.executemany("insert into users values(?)",[("ann",),("bob",)]); q="select name from users where name = \x27"+sys.argv[1]+"\x27"; print(q); print(d.execute(q).fetchall())' "x' or 'a'='a"
```

Read the query that was printed: your `'` ended the name, and the rest became part of the query.
"The name is x, **or** a equals a" is true for every user, so it returned all of them.

Three pieces make most SQL injections:

| Piece | What it does |
|---|---|
| `'` | ends the text the program opened |
| `or 1=1` | a condition that is always true |
| `--` | a comment: the database ignores the rest of the line, for example a password check |

The first test is always a single `'`: if the page answers with an error instead of "wrong name",
the input reaches the query. The cure is a **bound parameter**: the program sends the query and the
value separately, and the value can never become SQL. You fix one yourself in lab 8.4.

```quiz
A login runs: … where email = 'INPUT' and password = '…'. Why is `--` useful in INPUT?
- [x] It makes the database ignore the password check behind it
- [ ] It deletes the password
- [ ] It logs out the other users
> Everything after -- is a comment.
```

## Is this yours? Access control

Logging in answers "who are you?". **Access control** answers "may you do this?", and the server
must ask it for every single request. A classic mistake: the address holds a number, like
`/orders/1041`, and the server returns whatever number it is asked for. The attacker just counts.

A login gives the browser a proof (a **token** or a cookie) that it sends with each request, and
pages often keep small values, such as the number of your basket, in the browser's storage. In the
developer tools they are under **Application** (Firefox: **Storage**). Everything there can be
changed by the person in front of the browser.

```quiz
Which check stops the counting attacker?
- [ ] Numbers that are hard to guess, only
- [ ] Hiding the number in the browser's storage
- [x] The server compares the owner of the order with the person who is logged in
> Hard-to-guess numbers help a little, but links leak. The server has to check.
```

## Files nobody meant to publish

Web servers hand out folders. When a folder has no start page, some servers list every file in it.
Backups, notes and old exports end up there "for a moment". Places attackers try first:

| Address | What it does |
|---|---|
| `/robots.txt` | tells search engines which folders to leave out, and so tells everyone where they are |
| `/sitemap.xml` | a list of the site's pages |
| `/.git/`, `/.env` | the source code or the settings, copied to the server by mistake |
| `/backup/`, `/old/`, `/files/` | names people like to use |

Make a folder with a "forgotten" file and serve it for 20 seconds, only inside this VM:

```run
mkdir -p /tmp/site && echo 'salaries 2026' > /tmp/site/export.csv && (timeout 20 python3 -m http.server 8099 --bind 127.0.0.1 --directory /tmp/site >/dev/null 2>&1 &) ; sleep 1; curl -s http://127.0.0.1:8099/ | grep href
```

Nobody linked to `export.csv`, and there it is.

## Passwords people choose

A login is only as good as its password. Attackers don't try every combination: they try lists of
the passwords people really use, and simple patterns such as the name of the account plus a few
digits. How many tries is "a word and up to three digits"?

```run
python3 -c 'words=1000; print(words*(1+10+100+1000), "tries for 1000 common words")'
```

About a million: minutes for a program, if the login lets it try. That's why a good login also
slows down after a few failures, refuses well-known passwords, and asks for a second factor.
Account names are rarely secret: email addresses stand in reviews, comments and error messages.

## Errors that talk too much

When something goes wrong, the user should get a short, friendly answer, and the details should go
into the server's log. This one is handled well: a product that doesn't exist.

```run
curl -s -w '\nHTTP %{http_code}\n' http://sec:3000/api/Products/999999
```

Handled badly, the same moment shows a **stack trace**: the list of source files and lines the
program was in. That tells an attacker which framework it uses, in which version, and where its
files are. Status codes help you to spot it:

| Code | What it does |
|---|---|
| `4xx` | the server understood and refused: a mistake it expected |
| `500` | the program failed in a way nobody planned: look closely at the answer |

```quiz
Which answer is best for an unexpected error?
- [ ] The full stack trace, so users can report it
- [x] "Something went wrong" with an error number; the details are in the server's log
- [ ] An empty page with code 200
> The number lets the team find the entry in the log without telling an attacker anything.
```

## Collect the flags

Juice Shop notices when you solved a challenge and shows a green message at the top of the page,
here with a **flag** of 40 characters. Attacks you send with `curl` count too: the message waits
until a Juice Shop page is open. Other challenges you solve on the way give flags as well; the
**Practice** page only wants five.

**Copy a flag before you reload or leave the page**: Juice Shop shows each message only once. If one
is gone, keep a Juice Shop page open and ask for it again, with the challenge's name:

`curl -G --data-urlencode 'challenge=NAME' http://sec:3000/rest/repeat-notification`

Your answers go into a file on sec. This shows where:

```run
ls -ld ~/answers
```

`nano ~/answers/flags.txt` opens it; save with Ctrl+O and Enter, leave with Ctrl+X.

| Command | What it does |
|---|---|
| `curl -s URL` | get a page or data |
| `curl -s -i URL` | the same, with the status code and headers |
| `curl -s URL \| jq .` | show JSON in a readable way |
| F12, **Network** | every request the page sends |
| F12, **Application** or **Storage** | what the page keeps in your browser |
| `nano FILE` | edit a file |
