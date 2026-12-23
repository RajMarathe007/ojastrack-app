package config

import (
	"slices"
	"strings"
	"testing"
)

// env turns a map into the getenv function Load expects.
func env(vars map[string]string) func(string) string {
	return func(key string) string { return vars[key] }
}

var goodSecret = strings.Repeat("s", MinSecretBytes)

func TestLoadDefaults(t *testing.T) {
	cfg, err := Load(env(nil))
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	if cfg.Port != "8080" || cfg.Env != Development || cfg.SQLitePath != "./ojastrack.db" {
		t.Errorf("defaults = port %q, env %q, sqlite %q", cfg.Port, cfg.Env, cfg.SQLitePath)
	}
	if cfg.UsesPostgres() {
		t.Error("UsesPostgres() = true without DATABASE_URL")
	}
	if !slices.Equal(cfg.CORSOrigins, []string{"*"}) {
		t.Errorf("CORSOrigins = %q, want [*]", cfg.CORSOrigins)
	}
	if !cfg.SecretGenerated || len(cfg.JWTSecret) != MinSecretBytes {
		t.Errorf("development without JWT_SECRET: generated %v, %d bytes", cfg.SecretGenerated, len(cfg.JWTSecret))
	}
	if cfg.TrustedPlatform != "" {
		t.Errorf("TrustedPlatform = %q without TRUSTED_PLATFORM, want empty", cfg.TrustedPlatform)
	}
	if cfg.MaxAccountBytes != 0 {
		t.Errorf("MaxAccountBytes = %d without MAX_ACCOUNT_BYTES, want 0 (the syncer's default)", cfg.MaxAccountBytes)
	}
}

func TestLoadReadsEverySetting(t *testing.T) {
	cfg, err := Load(env(map[string]string{
		"PORT":              " 9000 ",
		"APP_ENV":           "production",
		"DATABASE_URL":      "postgresql://u:p@db.example.com/app?sslmode=require",
		"JWT_SECRET":        goodSecret,
		"CORS_ORIGINS":      "https://a.example, ,https://b.example",
		"MAX_ACCOUNT_BYTES": " 52428800 ",
		"TRUSTED_PLATFORM":  "cloudflare",
	}))
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	if cfg.Port != "9000" || cfg.Env != Production || !cfg.UsesPostgres() {
		t.Errorf("got port %q, env %q, postgres %v", cfg.Port, cfg.Env, cfg.UsesPostgres())
	}
	if string(cfg.JWTSecret) != goodSecret || cfg.SecretGenerated {
		t.Error("JWT_SECRET was not used as given")
	}
	if want := []string{"https://a.example", "https://b.example"}; !slices.Equal(cfg.CORSOrigins, want) {
		t.Errorf("CORSOrigins = %q, want %q", cfg.CORSOrigins, want)
	}
	if cfg.TrustedPlatform != Cloudflare {
		t.Errorf("TrustedPlatform = %q, want %q", cfg.TrustedPlatform, Cloudflare)
	}
	if cfg.MaxAccountBytes != 50<<20 {
		t.Errorf("MaxAccountBytes = %d, want 50 MB", cfg.MaxAccountBytes)
	}
}

func TestLoadRejectsBadSettings(t *testing.T) {
	production := map[string]string{
		"APP_ENV":      "production",
		"DATABASE_URL": "postgres://u:p@db.example.com/app",
		"JWT_SECRET":   goodSecret,
	}
	// with returns production's settings with some of them changed.
	with := func(changes map[string]string) map[string]string {
		vars := map[string]string{}
		for k, v := range production {
			vars[k] = v
		}
		for k, v := range changes {
			vars[k] = v
		}
		return vars
	}

	tests := []struct {
		name    string
		vars    map[string]string
		wantErr string
	}{
		{"port not a number", with(map[string]string{"PORT": "http"}), "PORT"},
		{"port out of range", with(map[string]string{"PORT": "70000"}), "PORT"},
		{"unknown environment", with(map[string]string{"APP_ENV": "staging"}), "APP_ENV"},
		{"database url not postgres", with(map[string]string{"DATABASE_URL": "mysql://db"}), "DATABASE_URL"},
		{"production without database", with(map[string]string{"DATABASE_URL": ""}), "DATABASE_URL is required"},
		{"production without secret", with(map[string]string{"JWT_SECRET": ""}), "JWT_SECRET is required"},
		{"short secret", with(map[string]string{"JWT_SECRET": "too-short"}), "at least 32 bytes"},
		{"short secret in development", map[string]string{"JWT_SECRET": "too-short"}, "at least 32 bytes"},
		{"no cors origins", with(map[string]string{"CORS_ORIGINS": " , "}), "CORS_ORIGINS"},
		{"unknown platform", with(map[string]string{"TRUSTED_PLATFORM": "fastly"}), "TRUSTED_PLATFORM"},
		{"account limit not a number", with(map[string]string{"MAX_ACCOUNT_BYTES": "100MB"}), "MAX_ACCOUNT_BYTES"},
		{"account limit under 4 MB", with(map[string]string{"MAX_ACCOUNT_BYTES": "4194303"}), "MAX_ACCOUNT_BYTES"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := Load(env(tt.vars))
			if err == nil {
				t.Fatalf("Load succeeded, want an error mentioning %q", tt.wantErr)
			}
			if !strings.Contains(err.Error(), tt.wantErr) {
				t.Errorf("error %q does not mention %q", err, tt.wantErr)
			}
		})
	}
}
