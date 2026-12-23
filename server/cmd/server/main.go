// Command server runs the OjasTrack sync server.
//
// It reads its settings from environment variables (see the config
// package), opens and migrates the database, and serves the API until it
// receives SIGINT (Ctrl+C) or SIGTERM (what Render sends before a restart),
// then finishes the requests in flight and exits.
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/auth"
	"github.com/RajMarathe007/ojastrack-app/server/internal/config"
	"github.com/RajMarathe007/ojastrack-app/server/internal/httpapi"
	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// shutdownTimeout is how long requests in flight get to finish after a stop
// signal. Render waits 30 seconds before killing the process, so this ends
// well before that.
const shutdownTimeout = 20 * time.Second

func main() {
	if err := run(context.Background(), os.Getenv, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, "server:", err)
		os.Exit(1)
	}
}

// run is the whole program. It returns errors instead of exiting, so the
// deferred cleanups (closing the database) always run, and main is the only
// place that decides the exit code.
func run(ctx context.Context, getenv func(string) string, stdout io.Writer) error {
	cfg, err := config.Load(getenv)
	if err != nil {
		return fmt.Errorf("config: %w", err)
	}

	logger := newLogger(cfg.Env, stdout)
	slog.SetDefault(logger)
	if cfg.SecretGenerated {
		logger.Warn("JWT_SECRET is not set, so a random one is used: access tokens stop working at every restart")
	}

	// ctx is cancelled when a stop signal arrives.
	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()

	st, err := store.Open(cfg.DatabaseURL, cfg.SQLitePath)
	if err != nil {
		return err
	}
	defer st.Close()
	if err := st.Migrate(ctx); err != nil {
		return err
	}

	authService, err := auth.NewService(st, auth.Config{Secret: cfg.JWTSecret})
	if err != nil {
		return err
	}

	// Gin's debug mode prints every route and a warning at startup; the
	// request log below replaces all of that.
	gin.SetMode(gin.ReleaseMode)
	handler := httpapi.New(httpapi.Options{
		Auth:             authService,
		Syncer:           syncer.New(st, syncer.Config{MaxAccountBytes: cfg.MaxAccountBytes}),
		Store:            st,
		Logger:           logger,
		CORSOrigins:      cfg.CORSOrigins,
		BehindCloudflare: cfg.TrustedPlatform == config.Cloudflare,
	})

	srv := &http.Server{
		Addr:    ":" + cfg.Port,
		Handler: handler,
		// Timeouts keep slow or stalled clients from holding connections
		// forever. Reading a full 2 MB sync body over a weak phone signal
		// can take a while, so the read and write limits are generous.
		// GET /v1/export extends both for itself: see its handler.
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       60 * time.Second,
		WriteTimeout:      90 * time.Second,
		IdleTimeout:       120 * time.Second,
		ErrorLog:          slog.NewLogLogger(logger.Handler(), slog.LevelWarn),
	}

	// Listening first, rather than inside ListenAndServe, means a taken
	// port is reported right here and "listening" is logged only once it
	// is true.
	ln, err := net.Listen("tcp", srv.Addr)
	if err != nil {
		return fmt.Errorf("listen: %w", err)
	}
	logger.Info("listening", "addr", ln.Addr().String(), "env", cfg.Env, "database", databaseName(cfg))

	// Serve blocks, so it runs in its own goroutine while this one waits
	// for either a serving error or a stop signal.
	serveErr := make(chan error, 1)
	go func() { serveErr <- srv.Serve(ln) }()

	select {
	case err := <-serveErr:
		return fmt.Errorf("serve: %w", err)
	case <-ctx.Done():
		stop() // a second Ctrl+C now kills the process at once
	}

	logger.Info("shutting down")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), shutdownTimeout)
	defer cancel()
	// Shutdown stops accepting connections and waits for requests in flight.
	if err := srv.Shutdown(shutdownCtx); err != nil {
		return fmt.Errorf("shutdown: %w", err)
	}
	if err := <-serveErr; !errors.Is(err, http.ErrServerClosed) {
		return fmt.Errorf("serve: %w", err)
	}
	logger.Info("stopped")
	return nil
}

// newLogger logs JSON in production, where Render's log viewer can search
// its fields, and readable text everywhere else. Both handlers implement
// the slog.Handler interface, so the rest of the program does not care.
func newLogger(env string, w io.Writer) *slog.Logger {
	var h slog.Handler
	if env == config.Production {
		h = slog.NewJSONHandler(w, nil)
	} else {
		h = slog.NewTextHandler(w, nil)
	}
	return slog.New(h)
}

// databaseName says which database is in use, for the startup log line.
// It never includes the URL, which holds the database password.
func databaseName(cfg config.Config) string {
	if cfg.UsesPostgres() {
		return "postgres"
	}
	return "sqlite " + cfg.SQLitePath
}
