package httpapi_test

import (
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
)

// While a sync of an account is running, a second sync of the same account
// is turned away at once with 429 and Retry-After, so it cannot sit on a
// database connection waiting for the first. Other accounts are not
// affected.
func TestSyncOneAtATimePerUser(t *testing.T) {
	s := newServer(t)
	raj := s.register("raj@example.com").AccessToken
	other := s.register("other@example.com").AccessToken

	// The first sync's body arrives through a pipe, so the request stays
	// in flight, holding the account's lock, until the test closes it.
	bodyReader, bodyWriter := io.Pipe()
	t.Cleanup(func() { bodyWriter.Close() }) // if the test stops early
	req := httptest.NewRequest(http.MethodPost, "/v1/sync", bodyReader)
	req.Header.Set("Authorization", "Bearer "+raj)
	req.Header.Set("Content-Type", "application/json")
	first := httptest.NewRecorder()
	done := make(chan struct{})
	go func() {
		defer close(done)
		s.handler.ServeHTTP(first, req)
	}()
	// A write to a pipe returns only once the other end has read it: from
	// here on the first sync is reading its body, past the lock.
	if _, err := io.WriteString(bodyWriter, `{"device_id":"`+phoneA+`",`); err != nil {
		t.Fatalf("writing the first body: %v", err)
	}

	second := s.post("/v1/sync", raj, map[string]any{"device_id": phoneB})
	expectError(t, second, http.StatusTooManyRequests, "sync_in_progress")
	if got := second.Header().Get("Retry-After"); got != "1" {
		t.Errorf("Retry-After = %q, want 1", got)
	}
	expectStatus(t, s.post("/v1/sync", other, map[string]any{"device_id": phoneC}), http.StatusOK)
	expectStatus(t, s.get("/v1/me", raj), http.StatusOK)

	io.WriteString(bodyWriter, `"changes":[]}`)
	bodyWriter.Close()
	<-done
	expectStatus(t, first, http.StatusOK)

	// The lock was given back.
	expectStatus(t, s.post("/v1/sync", raj, map[string]any{"device_id": phoneB}), http.StatusOK)
}

// Only a few syncs run at once from everyone together (maxSyncsInFlight,
// 8), each counted until its answer is written, so that many accounts
// syncing at the same moment cannot use up the server's memory. One more
// is turned away at once with 429 server_busy and Retry-After.
func TestSyncsInFlightAreCapped(t *testing.T) {
	const inFlight = 8 // maxSyncsInFlight
	s := newServer(t)
	var tokens []string
	for i := range inFlight + 1 {
		tokens = append(tokens, s.register(fmt.Sprintf("user%d@example.com", i)).AccessToken)
	}

	// Eight syncs of eight accounts, each held open by a body that has not
	// finished arriving, as from a slow phone.
	type held struct {
		body *io.PipeWriter
		rec  *httptest.ResponseRecorder
		done chan struct{}
	}
	var syncs []held
	for _, token := range tokens[:inFlight] {
		bodyReader, bodyWriter := io.Pipe()
		t.Cleanup(func() { bodyWriter.Close() }) // if the test stops early
		req := httptest.NewRequest(http.MethodPost, "/v1/sync", bodyReader)
		req.Header.Set("Authorization", "Bearer "+token)
		req.Header.Set("Content-Type", "application/json")
		h := held{body: bodyWriter, rec: httptest.NewRecorder(), done: make(chan struct{})}
		go func() {
			defer close(h.done)
			s.handler.ServeHTTP(h.rec, req)
		}()
		// Returns once the handler has read it: the sync holds its place.
		if _, err := io.WriteString(bodyWriter, `{"device_id":"`+phoneA+`",`); err != nil {
			t.Fatalf("writing a body: %v", err)
		}
		syncs = append(syncs, h)
	}

	last := tokens[inFlight]
	rec := s.post("/v1/sync", last, map[string]any{"device_id": phoneA})
	expectError(t, rec, http.StatusTooManyRequests, "server_busy")
	if got := rec.Header().Get("Retry-After"); got != "2" {
		t.Errorf("Retry-After = %q, want 2", got)
	}
	// A second sync of an account that is already syncing is told so, and
	// does not count against the others.
	expectError(t, s.post("/v1/sync", tokens[0], map[string]any{"device_id": phoneB}), http.StatusTooManyRequests, "sync_in_progress")
	// Everything else still works.
	expectStatus(t, s.get("/v1/me", last), http.StatusOK)

	for _, h := range syncs {
		io.WriteString(h.body, `"changes":[]}`)
		h.body.Close()
		<-h.done
		expectStatus(t, h.rec, http.StatusOK)
	}
	// The places were given back.
	expectStatus(t, s.post("/v1/sync", last, map[string]any{"device_id": phoneA}), http.StatusOK)
}
