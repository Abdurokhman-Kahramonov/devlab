package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func get(t *testing.T, path string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	newMux(appName(), "lab1").ServeHTTP(rec, httptest.NewRequest(http.MethodGet, path, nil))
	return rec
}

func TestRoot(t *testing.T) {
	t.Setenv("APP_VERSION", "")
	rec := get(t, "/")
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rec.Code)
	}
	if got := rec.Body.String(); got != "Hello from go-hello on lab1\n" {
		t.Fatalf("body = %q", got)
	}
}

func TestRootNamesTheVersion(t *testing.T) {
	t.Setenv("APP_VERSION", "1.1")
	if got := get(t, "/").Body.String(); got != "Hello from go-hello 1.1 on lab1\n" {
		t.Fatalf("body = %q", got)
	}
}

func TestHealth(t *testing.T) {
	rec := get(t, "/health")
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"UP"`) {
		t.Fatalf("status = %d, body = %q", rec.Code, rec.Body.String())
	}
}

func TestUnknownPathIs404(t *testing.T) {
	if rec := get(t, "/nope"); rec.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404", rec.Code)
	}
}

func TestAddrFromEnv(t *testing.T) {
	cases := []struct{ host, port, want string }{
		{"", "9090", ":9090"},
		{"", "", ":8080"},
		{"127.0.0.1", "9001", "127.0.0.1:9001"},
		{"127.0.0.1", "", "127.0.0.1:8080"},
		{"::1", "9001", "[::1]:9001"},
	}
	for _, c := range cases {
		t.Setenv("HOST", c.host)
		t.Setenv("PORT", c.port)
		if got := addr(); got != c.want {
			t.Errorf("HOST=%q PORT=%q: addr() = %q, want %q", c.host, c.port, got, c.want)
		}
	}
}
