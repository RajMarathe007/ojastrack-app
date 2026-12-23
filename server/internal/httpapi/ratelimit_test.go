package httpapi_test

import (
	"bytes"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestAuthRateLimitPerIP(t *testing.T) {
	s := newServer(t)
	login := func(ip string) int {
		rec := s.do(request{method: http.MethodPost, path: "/v1/auth/login", ip: ip,
			body: map[string]string{"email": "nobody@example.com", "password": "whatever-it-is"}})
		return rec.Code
	}

	for i := range 10 {
		if code := login("198.51.100.7"); code == http.StatusTooManyRequests {
			t.Fatalf("request %d of 10 was rate limited", i+1)
		}
	}

	rec := s.do(request{method: http.MethodPost, path: "/v1/auth/login", ip: "198.51.100.7",
		body: map[string]string{"email": "nobody@example.com", "password": "whatever-it-is"}})
	expectError(t, rec, http.StatusTooManyRequests, "rate_limited")
	// The bucket refills one request every 6 seconds.
	if retry, err := strconv.Atoi(rec.Header().Get("Retry-After")); err != nil || retry < 1 || retry > 6 {
		t.Errorf("Retry-After = %q, want 1 to 6 seconds", rec.Header().Get("Retry-After"))
	}

	// Every auth endpoint shares the same limit.
	rec = s.do(request{method: http.MethodPost, path: "/v1/auth/refresh", ip: "198.51.100.7", body: map[string]string{"refresh_token": "x"}})
	expectError(t, rec, http.StatusTooManyRequests, "rate_limited")

	// Another address has its own limit.
	if code := login("203.0.113.9"); code == http.StatusTooManyRequests {
		t.Error("a different IP address was rate limited")
	}

	// Six seconds later, one more request fits.
	s.clock.Advance(6 * time.Second)
	if code := login("198.51.100.7"); code == http.StatusTooManyRequests {
		t.Error("still limited after the bucket refilled one token")
	}
	if code := login("198.51.100.7"); code != http.StatusTooManyRequests {
		t.Errorf("second request after 6 s: status %d, want 429", code)
	}
}

// The per-IP limit uses the address Render's proxy puts in
// X-Forwarded-For, but only when the request really comes from a private
// network: a client cannot pick a new address for each request.
func TestAuthRateLimitTrustsOnlyPrivateProxies(t *testing.T) {
	s := newServer(t)
	login := func(peer, forwardedFor string) int {
		return s.do(request{method: http.MethodPost, path: "/v1/auth/login", ip: peer,
			header: map[string]string{"X-Forwarded-For": forwardedFor},
			body:   map[string]string{"email": "nobody@example.com", "password": "whatever-it-is"}}).Code
	}

	// A client on the internet sends a different made-up address each
	// time: the limit still applies to its real address.
	for i := range 10 {
		login("198.51.100.7", "192.0.2."+strconv.Itoa(i))
	}
	if code := login("198.51.100.7", "192.0.2.99"); code != http.StatusTooManyRequests {
		t.Errorf("spoofed X-Forwarded-For escaped the limit: status %d", code)
	}

	// Behind the proxy, each caller is limited separately.
	for range 10 {
		login("10.0.0.5", "203.0.113.1")
	}
	if code := login("10.0.0.5", "203.0.113.1"); code != http.StatusTooManyRequests {
		t.Errorf("caller behind the proxy was not limited: status %d", code)
	}
	if code := login("10.0.0.5", "203.0.113.2"); code == http.StatusTooManyRequests {
		t.Error("another caller behind the same proxy was limited")
	}
}

func TestSyncRateLimitPerUser(t *testing.T) {
	s := newServer(t)
	raj := s.register("raj@example.com").AccessToken
	other := s.register("other@example.com").AccessToken
	body := map[string]any{"device_id": phoneA}

	for i := range 120 {
		if rec := s.post("/v1/sync", raj, body); rec.Code != http.StatusOK {
			t.Fatalf("sync %d of 120: status %d, %s", i+1, rec.Code, rec.Body)
		}
	}
	rec := s.post("/v1/sync", raj, body)
	expectError(t, rec, http.StatusTooManyRequests, "rate_limited")
	if rec.Header().Get("Retry-After") != "1" {
		t.Errorf("Retry-After = %q, want 1 (a token every half second)", rec.Header().Get("Retry-After"))
	}

	// Other users are not affected, and other endpoints are not limited.
	expectStatus(t, s.post("/v1/sync", other, body), http.StatusOK)
	expectStatus(t, s.get("/v1/me", raj), http.StatusOK)

	s.clock.Advance(time.Second)
	expectStatus(t, s.post("/v1/sync", raj, body), http.StatusOK)
}

// IPv6 callers are limited per /64 network, the block one customer usually
// gets, so changing the last 64 bits of the address does not escape the
// limit.
func TestAuthRateLimitPerIPv6Network(t *testing.T) {
	s := newServer(t)
	login := func(ip string) int {
		return s.do(request{method: http.MethodPost, path: "/v1/auth/login", ip: "[" + ip + "]",
			body: map[string]string{"email": "nobody@example.com", "password": "whatever-it-is"}}).Code
	}
	for i := range 10 {
		login("2001:db8:1:2::" + strconv.FormatInt(int64(i+1), 16))
	}
	if code := login("2001:db8:1:2:ffff::1"); code != http.StatusTooManyRequests {
		t.Errorf("another address in the same /64: status %d, want 429", code)
	}
	if code := login("2001:db8:1:3::1"); code == http.StatusTooManyRequests {
		t.Error("an address in another /64 was limited")
	}
}

// On Render, requests come through Cloudflare and then Render's proxy, so
// X-Forwarded-For holds the caller and then a Cloudflare edge server, and
// the peer is Render's proxy on a private address.
func TestClientAddressBehindCloudflare(t *testing.T) {
	const (
		proxy = "10.0.0.5"
		edge  = "104.22.17.40" // a Cloudflare address
	)
	type call struct{ caller, cfConnectingIP string }
	// loginFrom signs in as caller through the edge server, and returns
	// the status and the ip of the log line.
	loginFrom := func(s *server, logs *bytes.Buffer, c call) (int, string) {
		logs.Reset()
		header := map[string]string{"X-Forwarded-For": c.caller + ", " + edge}
		if c.cfConnectingIP != "" {
			header["CF-Connecting-IP"] = c.cfConnectingIP
		}
		code := s.do(request{method: http.MethodPost, path: "/v1/auth/login", ip: proxy, header: header,
			body: map[string]string{"email": "nobody@example.com", "password": "whatever-it-is"}}).Code
		_, rest, _ := strings.Cut(logs.String(), " ip=")
		if fields := strings.Fields(rest); len(fields) > 0 {
			return code, fields[0]
		}
		return code, ""
	}
	newLoggedServer := func(behindCloudflare bool) (*server, *bytes.Buffer) {
		logs := &bytes.Buffer{}
		s := newServer(t, func(cfg *setup) {
			cfg.router.Logger = slog.New(slog.NewTextHandler(logs, nil))
			cfg.router.BehindCloudflare = behindCloudflare
		})
		return s, logs
	}

	t.Run("without the setting, everyone behind the edge shares a limit", func(t *testing.T) {
		s, logs := newLoggedServer(false)
		_, ip := loginFrom(s, logs, call{caller: "203.0.113.1"})
		if ip != edge {
			t.Errorf("logged ip = %q, want the edge server %s (this is the problem the setting solves)", ip, edge)
		}
		for range 9 {
			loginFrom(s, logs, call{caller: "203.0.113.1"})
		}
		if code, _ := loginFrom(s, logs, call{caller: "203.0.113.2"}); code != http.StatusTooManyRequests {
			t.Errorf("another caller behind the same edge: status %d, want 429", code)
		}
	})

	t.Run("with the setting, CF-Connecting-IP names the caller", func(t *testing.T) {
		s, logs := newLoggedServer(true)
		_, ip := loginFrom(s, logs, call{caller: "203.0.113.1", cfConnectingIP: "203.0.113.1"})
		if ip != "203.0.113.1" {
			t.Errorf("logged ip = %q, want the caller 203.0.113.1", ip)
		}
		for range 9 {
			loginFrom(s, logs, call{caller: "203.0.113.1", cfConnectingIP: "203.0.113.1"})
		}
		if code, _ := loginFrom(s, logs, call{caller: "203.0.113.1", cfConnectingIP: "203.0.113.1"}); code != http.StatusTooManyRequests {
			t.Errorf("the eleventh request of one caller: status %d, want 429", code)
		}
		if code, _ := loginFrom(s, logs, call{caller: "203.0.113.2", cfConnectingIP: "203.0.113.2"}); code == http.StatusTooManyRequests {
			t.Error("another caller behind the same edge was limited")
		}
	})

	t.Run("with the setting but no CF-Connecting-IP, X-Forwarded-For counts as before", func(t *testing.T) {
		s, logs := newLoggedServer(true)
		if _, ip := loginFrom(s, logs, call{caller: "203.0.113.1"}); ip != edge {
			t.Errorf("logged ip = %q, want %s", ip, edge)
		}
	})
}
