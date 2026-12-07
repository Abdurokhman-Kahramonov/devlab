Two machines on a network talk by sending small pieces of data called **packets**. In this lesson
you find a machine's address, reach another machine by name, and then look **inside** the packets
with `tcpdump`.

This lab has two machines, `lab1` and `lab2`, each with its own terminal tab. **Run it** types into
the tab that is open, so check which tab you're on. Unless a step says otherwise, use `lab1`.

## Your machine's address: `ip`

Every machine on a network has an **IP address**, like `10.97.0.12`. `ip -4 addr` shows this machine's
addresses (`-4`: the usual IPv4 kind):

```run
ip -4 addr
```

Each block is a network **interface**: a network card, real or virtual. Ignore `lo` with
`127.0.0.1`: that's **loopback**, the machine talking to itself. The other interface (often `eth0` or `ens3`) has the real address, written like `10.97.0.12/24`. The address is
the part before the `/`.

```quiz
In `inet 10.97.0.12/24 … eth0`, what is the machine's address?
- [x] `10.97.0.12`
- [ ] `10.97.0.12/24`
- [ ] `127.0.0.1`
```

## Names instead of numbers

Numbers are hard to remember, so machines get **names**. On the internet, **DNS** servers turn
names into addresses (like a phone book). But before asking DNS, Linux looks in
the small file `/etc/hosts`, which pairs addresses with names. devlab writes the lab machines in there:

```run
cat /etc/hosts
```

`getent hosts NAME` asks "what address does this name have?", the same way programs do:

```run
getent hosts lab1
```

`getent` prints the address, then the name. (Cutting out just the address is a job for a text
tool; the hints show one if you need it.)

```quiz
Where does the name `lab1` get its address from on these machines?
- [x] The file `/etc/hosts`
- [ ] The internet's DNS servers
- [ ] The machine's own name, `hostname`
```

## Is it reachable? `ping`

`ping` sends a tiny "are you there?" packet and waits for the answer. `-c 3` stops after 3 tries
(without it, `ping` goes on until you press **Ctrl+C**):

```run
ping -c 3 lab2
```

Each answer line shows the round-trip time in milliseconds. `0% packet loss` means every packet came
back.

## Looking at packets: `tcpdump`

`tcpdump` shows the packets that pass through the machine. It needs `sudo`. The parts:

- `-i any`: listen on **any** network interface
- `-nn`: show **n**umbers, not names (faster and clearer)
- `-c 5`: stop after 5 packets (otherwise it runs until **Ctrl+C**)
- a filter at the end, like `port 22`: only packets to or from that port

Your terminal itself talks to this machine over SSH, port 22. So when you watch port 22, you see your
own connection:

```run
sudo tcpdump -i any -nn -c 5 port 22
```

Each line is one packet: the time, the interface and `In` or `Out`, then
`from-address.port > to-address.port`, and some details.

```quiz
What does `port 8000` at the end of a `tcpdump` command do?
- [x] Shows only packets to or from port 8000
- [ ] Sends packets to port 8000
- [ ] Opens port 8000 in the firewall
```

## Recording and reading later

`-w FILE` **w**rites the packets into a file instead of the screen, and `-r FILE` **r**eads them
later. `-A` prints the contents as text, so you can read what was sent.

Record 5 packets of your SSH traffic into a file. While it records it prints nothing, so if it
doesn't come back, press **Enter** a few times (your keystrokes are SSH packets too), or **Ctrl+C**:

```run
sudo tcpdump -i any -nn -c 5 -w /tmp/practice.pcap port 22
```

Read it back:

```run
tcpdump -nn -r /tmp/practice.pcap
```

Why `/tmp`? `tcpdump` gives up its root rights before writing, so it can't write into your home
folder. And end the file name with `.pcap` (**p**acket **cap**ture), the usual name for these files:
Ubuntu's safety rules let `tcpdump` write files with endings like that, and block most others.

SSH is encrypted, so `-A` would only show gibberish here. Plain **HTTP**, the language of web pages
(`http://…`), is not encrypted: record it
with `-A` and you can read the request, like `GET /page HTTP/1.1`.

A real recording usually works like this:

1. in the **`lab1`** tab, start `sudo tcpdump -i any -w FILE port PORT` (no `-c`: it keeps recording)
2. switch to the **`lab2`** tab and make the traffic, for example with `curl`
3. come back to **`lab1`** and press **Ctrl+C** to stop recording
4. read it with `tcpdump -r FILE -A`

```quiz
`tcpdump` is recording without `-c`. How do you stop it?
- [x] Press Ctrl+C in that terminal
- [ ] Close the lab2 tab
- [ ] Run `tcpdump -r` in the same terminal
```

## You're ready

| Command | What it does |
|---|---|
| `ip -4 addr` | This machine's addresses |
| `cat /etc/hosts`, `getent hosts NAME` | Which address a name has |
| `ping -c 3 NAME` | Is it reachable? |
| `sudo tcpdump -i any -nn port PORT` | Watch packets of one port live (Ctrl+C stops) |
| `sudo tcpdump -i any -w /tmp/FILE.pcap port PORT` | Record them into a file |
| `tcpdump -r /tmp/FILE.pcap -A` | Read a recording, contents as text |
| `curl http://NAME:PORT/path` | Fetch a page from another machine |

Press **Go to practice**.
