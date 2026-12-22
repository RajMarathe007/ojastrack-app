package httpapi_test

import (
	"net/http"
	"strconv"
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
