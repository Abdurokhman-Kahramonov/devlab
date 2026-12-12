# Fast builds with the layer cache

The blog team complains that every image build takes ages, even after changing one line of a
template, and that `docker build` first "transfers" hundreds of megabytes. `~/blog` holds the
django-blog with the Dockerfile they use. It works, but:

- it copies all the code **before** `pip install`, so any code change reinstalls every
  dependency;
- there is no `.dockerignore`, so Docker receives the whole folder as the build context:
  a `.venv/`, a `media-archive/`, the `.git/` history and a local `db.sqlite3`, about 200 MB,
  and all of it lands in the image.

## Your task
1. Reorder `~/blog/Dockerfile` so that `requirements.txt` is copied and installed **before** the
   rest of the code is copied. Keep everything else working (same entrypoint, user, port).
2. Write `~/blog/.dockerignore` so that `.venv`, `media-archive`, `.git` and `db.sqlite3` are
   not sent to Docker.
3. Build the image as `blog:fast`.

## Done when
- `blog:fast` exists.
- The check copies `~/blog`, builds it, changes `blog/views.py` and builds again: the second
  build takes the `pip install` step from the cache (`CACHED`), and its image contains the
  changed file.
- The build context is under 5 MB (the "transferring context" line of `--progress=plain`).
- The image holds no `.venv`, `media-archive`, `.git` or `db.sqlite3`.
- A container from the rebuilt image answers `/health` within 60 s.

## Commands you'll use
`nano`, `docker build -t … .`, `docker build --progress=plain …`, `du -sh`, `docker history`.
