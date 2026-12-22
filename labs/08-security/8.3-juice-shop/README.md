# OWASP Top 10 on Juice Shop

Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

Your company is about to buy a small online juice shop, and you are asked to look at it the way an
attacker would before the contract is signed. The shop runs on **sec**: it is **OWASP Juice Shop**,
a web shop that is full of security holes on purpose, made for exactly this kind of practice. Open
it with the **Open Juice Shop** button (port 3000 of sec), or from sec's terminal at
`http://sec:3000`.

The **OWASP Top 10** is a list of the ten most important kinds of security risk in web
applications, from OWASP, an open community for application security. Its newest edition is from
2025. Juice Shop counts every hole you find as a solved **challenge**, and here it runs in **CTF
mode** ("capture the flag"): each solved challenge shows a **flag**, a 40-character code in the
green message at the top of the page. Only this machine, set up this time, makes these flags.

## Your task
1. Solve these five Juice Shop challenges. Each one belongs to another category of the OWASP Top
   10:2025:

   | Challenge | What to do |
   |---|---|
   | **Login Admin** | Log in with the administrator's account, without knowing the password, by changing the login query |
   | **View Basket** | Look at another customer's shopping basket |
   | **Confidential Document** | Read a confidential document that the shop left where anybody can download it |
   | **Password Strength** | Log in as the administrator with his real password, which is weak enough to guess |
   | **Error Handling** | Make the shop show an error that tells an attacker more than it should |

2. Copy each flag from its green message, before you reload or leave the page, into
   `~/answers/flags.txt` on sec: **one line per challenge**, the flag first, then the OWASP Top
   10:2025 category the challenge belongs to. For example (a made-up flag):

   ```
   0123456789abcdef0123456789abcdef01234567 Software Supply Chain Failures
   ```

   Juice Shop's Score Board uses some category names of its own. For these five challenges the
   check accepts both the 2025 name and Juice Shop's name.

Leave Juice Shop running. It has no way out of sec: it can't reach the internet, your computer
or the other lab machines, so nothing you do to it leaves the lab. Only your browser fetches the
page's fonts from Google. Still, don't type a real password or email address into it.

## Done when
- `~/answers/flags.txt` has a line with the flag of each of the five challenges, and each of these
  lines names the right category (the 2025 name, or Juice Shop's own name for it).
- Every flag in the file comes from this setup. A flag from another computer, from an earlier
  Start of this lab, or a made-up one counts as wrong. Flags of other challenges you solved here
  do no harm.
- Juice Shop still runs and answers on port 3000, still closed in by devlab's network and firewall
  rules.

The check doesn't ask Juice Shop what you solved: it works out the flags itself. So a restart of
Juice Shop, which empties its Score Board, costs you nothing once a flag is in your file.

## Commands you'll use
Most of the work happens in the browser: the shop's pages, and its developer tools (F12), whose
**Network** tab shows every request the page sends. From sec's terminal: `curl`, `jq`, and
`nano ~/answers/flags.txt`.
