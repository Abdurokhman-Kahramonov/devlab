# Find your way around the shell

You just joined a team. Before you can write any code you need a project folder, and someone asks
you to dig two files out of the shared data folder `/srv/data`, which nobody has tidied in years.

Everything happens in the terminal on `lab1`, as the user `learner`. Your home folder is
`/home/learner`, also written `~`.

## Your task
1. Create the folder `~/projects/webapp` with three subfolders: `src`, `tests` and `docs`.
2. Create `~/projects/webapp/README.md`. Its first line must be exactly `# webapp`.
3. Somewhere under `/srv/data` there is a file named exactly `report-2026.csv`. Copy it into
   `~/projects/webapp/docs/` (keep the name).
4. Exactly one file under `/srv/data` is bigger than 5 MB. Write its full path (for example
   `/srv/data/x/y/file.bin`) as the only line of `~/answers/big-file.txt`.

Work as `learner` (no `sudo` needed), so everything you create belongs to you.

## Done when
- `~/projects/webapp` has `src`, `tests` and `docs`.
- `README.md` starts with the line `# webapp`.
- `docs/report-2026.csv` is an exact copy of the original.
- `~/answers/big-file.txt` contains the path of the big file.
- Everything under `~/projects` belongs to `learner`.

## Commands you'll use
`pwd`, `ls`, `cd`, `mkdir -p`, `echo`, `cat`, `cp`, `find`, `>` (send output to a file).
