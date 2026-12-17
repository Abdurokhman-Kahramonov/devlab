#!/usr/bin/env bash
# devlab helpers for the small demo apps (project.md 11, decision D22), installed at
# /opt/devlab/lib/apps.sh. Setup scripts: `source /opt/devlab/lib/apps.sh; devlab_install_go_hello`.
#
# Module 2's apps come from the pinned apps-v0.2.0 GitHub Release, Module 3's source tarballs from
# apps-v0.3.0 (django-blog, shop-src; D29, D30), Module 4's go-hello from apps-v0.4.0 (D38), all
# checked against SHA-256 (D4). The helpers only put the files in place (owned by root, readable by
# all); creating the user, the systemd unit and the nginx site is the learner's job in the labs that
# teach it. Labs that start where an earlier one ended use the finished pieces below (2.10's
# go-hello unit and lb site, for 2.11).
# A download that already verifies is kept.
# Every step returns on failure by itself, so the helpers are safe even in `if` / `||`, where
# bash ignores `set -e`. The target dir must be root-owned (it is, by default): curl and chmod
# run as root there.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/apt.sh"

DEVLAB_APPS_VERSION=apps-v0.2.0
DEVLAB_APPS_BASE_URL=https://github.com/Abdurokhman-Kahramonov/devlab/releases/download
DEVLAB_GO_HELLO_SHA256_amd64=c1a80d6e2970b57b0ea01e1dc0f6b96676713c0bdd3606b5afcfeb1f6a8dede3
DEVLAB_GO_HELLO_SHA256_arm64=282cc47dbeabe1144d2e53ab76198135645b50fec44d5ea7577325cc7f8836db
DEVLAB_PY_HELLO_SHA256=ef0b510961b2579d273b29d07e516f01bf2a7f66019759ad2b81854a39d418db
# Module 3 (each release keeps its own files, so Module 1/2 pins don't move).
DEVLAB_APPS3_VERSION=apps-v0.3.0
DEVLAB_DJANGO_BLOG_SHA256=6a6ed34508bc9dcf7f5f1cb1d6da7d34c8cfaabbfa52f2441b6ede6ddb184516
DEVLAB_SHOP_SRC_SHA256=76ceaee1617d79a2e766d48382f3ee8e9e4b409be1fa73140f8bb581d5baaefa

# Module 4: go-hello that names its APP_VERSION in / (D38).
DEVLAB_APPS4_VERSION=apps-v0.4.0
DEVLAB_GO_HELLO4_SHA256_amd64=99fdfb6294cf12c4f92bfa51f5db6b1e4f51a9fc4e89ed939be54615c69ae24b
DEVLAB_GO_HELLO4_SHA256_arm64=9423ecfa9872892289e62de887e9ea6c7c1a6e86c30ffbde8bdfd76ed0d4a384

# devlab_apps_fetch <release file> <sha256> <destination> [release]
# Downloads a file of the apps release (default $DEVLAB_APPS_VERSION) unless the destination already
# has the right checksum.
devlab_apps_fetch() {
  local name=$1 sha=$2 dest=$3 release=${4:-$DEVLAB_APPS_VERSION}
  if test -f "$dest" && echo "$sha  $dest" | sha256sum -c --quiet - >/dev/null 2>&1; then
    return 0
  fi
  echo "Downloading $name ($release)..."
  curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 20 \
    --speed-limit 1000 --speed-time 60 --max-time 300 -o "$dest.tmp" "$DEVLAB_APPS_BASE_URL/$release/$name" || {
    rm -f "$dest.tmp"
    return 1
  }
  if ! echo "$sha  $dest.tmp" | sha256sum -c --quiet - >/dev/null 2>&1; then
    rm -f "$dest.tmp"
    echo "$name download is corrupt (SHA-256 mismatch)." >&2
    return 1
  fi
  mv "$dest.tmp" "$dest" || return 1
}

# devlab_install_go_hello [dir]  (default /opt/go-hello): the binary at <dir>/go-hello, mode 755.
# Run it with PORT (default 8080) and optionally HOST=127.0.0.1 to listen on loopback only.
devlab_install_go_hello() {
  local dir=${1:-/opt/go-hello} arch sha
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
    amd64) sha=$DEVLAB_GO_HELLO_SHA256_amd64 ;;
    arm64) sha=$DEVLAB_GO_HELLO_SHA256_arm64 ;;
    *)
      echo "go-hello has no build for $arch." >&2
      return 1
      ;;
  esac
  install -d -m 755 "$dir" || return 1
  devlab_apps_fetch "go-hello-linux-$arch" "$sha" "$dir/go-hello" || return 1
  chown root:root "$dir/go-hello" && chmod 755 "$dir/go-hello"
}

# devlab_fetch_go_hello <dest>: the apps-v0.4.0 binary at <dest>, mode 755 (Module 4's images).
devlab_fetch_go_hello() {
  local dest=$1 arch sha
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
    amd64) sha=$DEVLAB_GO_HELLO4_SHA256_amd64 ;;
    arm64) sha=$DEVLAB_GO_HELLO4_SHA256_arm64 ;;
    *)
      echo "go-hello has no build for $arch." >&2
      return 1
      ;;
  esac
  devlab_apps_fetch "go-hello-linux-$arch" "$sha" "$dest" "$DEVLAB_APPS4_VERSION" || return 1
  chmod 755 "$dest"
}

# devlab_install_py_hello [dir]  (default /opt/py-hello): app.py and requirements.txt in <dir>
# (extracted again on every call), plus Flask and gunicorn from Ubuntu's archive (no PyPI, D22).
# Run it with: gunicorn --chdir <dir> -b 127.0.0.1:9002 app:app
devlab_install_py_hello() {
  local dir=${1:-/opt/py-hello}
  local tarball=/var/cache/devlab/py-hello-$DEVLAB_APPS_VERSION.tar.gz
  devlab_apt_install python3-flask gunicorn || return 1
  install -d -m 755 "$dir" /var/cache/devlab || return 1
  devlab_apps_fetch py-hello.tar.gz "$DEVLAB_PY_HELLO_SHA256" "$tarball" || return 1
  tar -xzf "$tarball" -C "$dir" --no-same-owner app.py requirements.txt || return 1
  chown root:root "$dir/app.py" "$dir/requirements.txt" &&
    chmod 644 "$dir/app.py" "$dir/requirements.txt"
}

# devlab_go_hello_unit: go-hello.service for /opt/go-hello/go-hello on port 8080, every interface
# (lab 2.10's web servers). Writes the unit and reloads systemd; doesn't enable or start it.
devlab_go_hello_unit() {
  cat >/etc/systemd/system/go-hello.service <<'UNIT' || return 1
[Unit]
Description=go-hello demo app (answers with this machine's name)
After=network-online.target
Wants=network-online.target

[Service]
Environment=PORT=8080
ExecStart=/opt/go-hello/go-hello
DynamicUser=yes
Restart=on-failure
RestartSec=1

[Install]
WantedBy=multi-user.target
UNIT
  chmod 644 /etc/systemd/system/go-hello.service && systemctl daemon-reload
}

# devlab_hello_lb_site: lab 2.10's finished nginx site on lb (nginx installed): an upstream with
# web1 and web2 as the default site for port 80, failing over within about a second. Replaces the
# stock site, checks the configuration and restarts nginx.
devlab_hello_lb_site() {
  cat >/etc/nginx/sites-available/hello-lb <<'SITE' || return 1
upstream hello_backends {
    server web1:8080 max_fails=1 fail_timeout=10s;
    server web2:8080 max_fails=1 fail_timeout=10s;
}

server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    location / {
        proxy_pass http://hello_backends;
        proxy_connect_timeout 1s;
        proxy_next_upstream error timeout http_502 http_503 http_504;
        include proxy_params;
    }
}
SITE
  rm -f /etc/nginx/sites-enabled/default
  ln -sfn /etc/nginx/sites-available/hello-lb /etc/nginx/sites-enabled/hello-lb || return 1
  nginx -t || return 1
  # A restart, not a reload: on one vCPU the new workers of a reload need a moment to take over.
  systemctl restart nginx
}

# devlab_apps_extract <release file> <sha256> <dir> [release]: the source tarballs of Module 3 (default
# release $DEVLAB_APPS3_VERSION) and of later modules (8.4: shop-src of apps-v0.6.0). Fetches the
# tarball into /var/cache/devlab (kept, so setup run again on the same VM needs no download) and
# extracts it into <dir>, created if missing. Files are owned by the caller (root); a lab that
# hands them to the learner chowns <dir> afterwards. Existing files with the same names are
# overwritten, others are left alone.
devlab_apps_extract() {
  local name=$1 sha=$2 dir=$3 release=${4:-$DEVLAB_APPS3_VERSION}
  local tarball=/var/cache/devlab/${name%.tar.gz}-$release.tar.gz
  install -d -m 755 /var/cache/devlab || return 1
  devlab_apps_fetch "$name" "$sha" "$tarball" "$release" || return 1
  install -d -m 755 "$dir" || return 1
  tar -xzf "$tarball" -C "$dir" --no-same-owner
}

# devlab_fetch_django_blog <dir>: the django-blog source (manage.py, blogsite/, blog/,
# requirements.txt with hashes, README.md) in <dir> (labs 3.3, 3.6; D29).
devlab_fetch_django_blog() {
  devlab_apps_extract django-blog.tar.gz "$DEVLAB_DJANGO_BLOG_SHA256" "$1"
}

# devlab_fetch_shop_src <dir>: the shop source (pom.xml, src/main) in <dir>, built with Maven inside
# a container in lab 3.5 (D30). The jar is target/shop.jar (finalName in the POM).
devlab_fetch_shop_src() {
  devlab_apps_extract shop-src.tar.gz "$DEVLAB_SHOP_SRC_SHA256" "$1"
}
