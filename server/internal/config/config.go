// Package config reads the server's settings from environment variables.
//
// All settings are read once at startup and checked right away, so a typo in
// the environment stops the server with a clear message instead of causing a
// confusing failure later.
package config

import (
	"crypto/rand"
	"errors"
	"fmt"
	"strconv"
	"strings"
)

// The environments the server knows. Production is stricter: it needs a real
// JWT secret and a Postgres database.
const (
	Development = "development"
	Production  = "production"
)

// MinSecretBytes is the shortest JWT_SECRET accepted. HS256 signs with a
// 256-bit key; a shorter secret makes tokens easier to forge than necessary.
const MinSecretBytes = 32

// Config holds every setting the server reads at startup.
type Config struct {
	Port        string   // PORT: the TCP port to listen on
	Env         string   // APP_ENV: Development or Production
	DatabaseURL string   // DATABASE_URL: a postgres:// URL, or empty for SQLite
	SQLitePath  string   // SQLITE_PATH: the SQLite file used when DatabaseURL is empty
	JWTSecret   []byte   // JWT_SECRET: the key that signs access tokens
	CORSOrigins []string // CORS_ORIGINS: browser origins allowed to call the API; "*" allows all

	// SecretGenerated is true when JWT_SECRET was not set in development and
	// a random secret was made for this run. Access tokens then stop
	// working at every restart and apps must refresh them: fine on a
	// laptop, wrong anywhere else.
	SecretGenerated bool
}

// Load reads the configuration through getenv: os.Getenv in main, a map
// lookup in tests. Taking the lookup as a parameter keeps Load free of global
// state, so tests need not touch the real environment.
func Load(getenv func(string) string) (Config, error) {
	cfg := Config{
		Port:        valueOr(getenv("PORT"), "8080"),
		Env:         valueOr(getenv("APP_ENV"), Development),
		DatabaseURL: strings.TrimSpace(getenv("DATABASE_URL")),
		SQLitePath:  valueOr(getenv("SQLITE_PATH"), "./ojastrack.db"),
		CORSOrigins: splitList(valueOr(getenv("CORS_ORIGINS"), "*")),
	}

	if port, err := strconv.Atoi(cfg.Port); err != nil || port < 1 || port > 65535 {
		return Config{}, fmt.Errorf("PORT must be a number from 1 to 65535, got %q", cfg.Port)
	}
	if cfg.Env != Development && cfg.Env != Production {
		return Config{}, fmt.Errorf("APP_ENV must be %q or %q, got %q", Development, Production, cfg.Env)
	}
	if cfg.DatabaseURL != "" && !isPostgresURL(cfg.DatabaseURL) {
		return Config{}, errors.New("DATABASE_URL must start with postgres:// or postgresql://")
	}
	if cfg.Env == Production && cfg.DatabaseURL == "" {
		// Free hosts such as Render wipe the local disk whenever the service
		// restarts or sleeps, so a SQLite file there would quietly lose
		// every account. Refusing to start is the safer failure.
		return Config{}, errors.New("DATABASE_URL is required in production: a SQLite file on the host's disk does not survive restarts")
	}
	if len(cfg.CORSOrigins) == 0 {
		return Config{}, errors.New("CORS_ORIGINS must list at least one origin, or * for all")
	}

	secret := getenv("JWT_SECRET")
	switch {
	case secret != "" && len(secret) < MinSecretBytes:
		return Config{}, fmt.Errorf("JWT_SECRET must be at least %d bytes, got %d", MinSecretBytes, len(secret))
	case secret != "":
		cfg.JWTSecret = []byte(secret)
	case cfg.Env == Production:
		return Config{}, errors.New("JWT_SECRET is required in production")
	default:
		cfg.JWTSecret = make([]byte, MinSecretBytes)
		rand.Read(cfg.JWTSecret) // crypto/rand.Read never fails since Go 1.24
		cfg.SecretGenerated = true
	}

	return cfg, nil
}

// UsesPostgres reports whether the server stores its data in Postgres
// rather than in a local SQLite file.
func (c Config) UsesPostgres() bool {
	return c.DatabaseURL != ""
}

// isPostgresURL reports whether url names a Postgres database. Neon's
// connection strings start with postgresql://; both spellings are standard.
func isPostgresURL(url string) bool {
	return strings.HasPrefix(url, "postgres://") || strings.HasPrefix(url, "postgresql://")
}

// valueOr returns value without surrounding spaces, or fallback when that
// leaves nothing.
func valueOr(value, fallback string) string {
	if v := strings.TrimSpace(value); v != "" {
		return v
	}
	return fallback
}

// splitList splits a comma-separated list, dropping spaces and empty items.
func splitList(list string) []string {
	var items []string
	for _, item := range strings.Split(list, ",") {
		if item = strings.TrimSpace(item); item != "" {
			items = append(items, item)
		}
	}
	return items
}
