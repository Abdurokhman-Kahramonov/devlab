# Users, groups and a shared folder

Two developers, Alice and Bob, join the team today. They need accounts on `lab1` and a folder where
they can share files. Charlie (from another team) already has an account and must **not** see the
team's files.

## Your task
1. Create a group named `devteam`.
2. Create the users `alice` and `bob`, each with a home folder (`/home/alice`, `/home/bob`) and
   `/bin/bash` as their shell. Both are members of `devteam`.
3. Create the folder `/srv/team`:
   - owner `root`, group `devteam`
   - members of `devteam` can read, write and enter it; everyone else has no access at all
   - files created inside it automatically belong to the group `devteam` (this is what the
     **setgid** bit on a folder does)
4. `charlie` stays out of `devteam`.

Creating users and changing owners needs `sudo`.

## Done when
- `devteam` exists, and `alice` and `bob` exist with home folders and bash, both in `devteam`.
- `/srv/team` is owned by `root:devteam` with mode `2770`.
- A file Alice creates in `/srv/team` gets the group `devteam`. Bob can write there. Charlie
  can't even list it.

## Commands you'll use
`groupadd`, `useradd`, `usermod`, `id`, `mkdir`, `chown`, `chmod`, `stat`, `ls -ld`.
