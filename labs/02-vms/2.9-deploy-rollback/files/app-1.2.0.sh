#!/usr/bin/env bash
# hello 1.2.0: this build reads its settings at start and crashes on them (a bug that slipped
# through). It never listens on its port.
echo "hello 1.2.0 starting, loading settings"
sleep 2
cat >&2 <<'EOF'
panic: assignment to entry in nil map

goroutine 1 [running]:
main.loadSettings(...)
	/build/hello/settings.go:41 +0x1c
main.main()
	/build/hello/main.go:27 +0x45
EOF
exit 2
