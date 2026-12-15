// go-hello: the smallest web app devlab learners deploy (project.md 11).
// GET / answers with the hostname, GET /health with {"status":"UP"}. It listens on HOST:PORT
// (PORT defaults to 8080, an empty HOST means every interface). With APP_VERSION set, / also names
// the version, so learners see a rollout happen (Module 4, decision D38).
package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"
)

func newMux(app, hostname string) *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		fmt.Fprintf(w, "Hello from %s on %s\n", app, hostname)
	})
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprint(w, `{"status":"UP"}`)
	})
	return mux
}

// appName is "go-hello", or "go-hello <version>" when APP_VERSION is set.
func appName() string {
	if v := os.Getenv("APP_VERSION"); v != "" {
		return "go-hello " + v
	}
	return "go-hello"
}

// addr is HOST:PORT. HOST is optional: empty means every interface; HOST=127.0.0.1 keeps the app
// reachable only through a reverse proxy on the same VM (lab 2.4, decision D22).
func addr() string {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	return net.JoinHostPort(os.Getenv("HOST"), port)
}

func main() {
	hostname, err := os.Hostname()
	if err != nil {
		hostname = "unknown-host"
	}
	srv := &http.Server{
		Addr:              addr(),
		Handler:           newMux(appName(), hostname),
		ReadHeaderTimeout: 5 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	go func() {
		log.Printf("go-hello listening on %s", srv.Addr)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("server failed: %v", err)
		}
	}()

	<-ctx.Done()
	log.Print("shutting down")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := srv.Shutdown(shutdownCtx); err != nil {
		log.Printf("shutdown: %v", err)
	}
}
