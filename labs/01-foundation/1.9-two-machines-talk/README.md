# Two machines talk

`lab1` serves a small web page on port `8000`. `lab2` is another machine on the same network.
Watch them talk: by name, by IP address, and packet by packet.

## Your task
1. On `lab2`, check that you can reach `lab1` **by name**: `ping -c 3 lab1`. Where does the name
   come from? (`getent hosts lab1`, `cat /etc/hosts`)
2. On `lab1`, start recording the web traffic with `tcpdump` into the file `/tmp/capture.pcap`.
   Only port `8000` is interesting.
3. While it records, on `lab2` fetch the page: `curl http://lab1:8000/hello.txt`
4. Back on `lab1`, stop `tcpdump` (`Ctrl+C`) and look inside the file: `tcpdump -r /tmp/capture.pcap -A`.
   Can you see the `GET` request?
5. On `lab1`, write the IP address of `lab2` (only the address) into `~/answers/lab2-ip.txt`.

## Done when
- `/tmp/capture.pcap` contains the HTTP request `GET /hello.txt`, sent from `lab2`.
- `~/answers/lab2-ip.txt` holds `lab2`'s IP address.

## Commands you'll use
`ping`, `getent hosts`, `ip -4 addr`, `sudo tcpdump -i any -w FILE port 8000`,
`tcpdump -r FILE -A`, `curl`.
