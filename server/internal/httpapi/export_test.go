package httpapi_test

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
)

// The streamed export writes exactly the JSON that encoding the whole
// answer at once gave before, minus the HTML escapes.
func TestExportBody(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken

	rec := s.get("/v1/export", token)
	expectStatus(t, rec, http.StatusOK)
	if want := `{"exported_at":` + strconv.FormatInt(startTime.Unix(), 10) + `,"records":[]}`; rec.Body.String() != want {
		t.Errorf("empty export = %s, want %s", rec.Body, want)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/json; charset=utf-8" {
		t.Errorf("Content-Type = %q", ct)
	}

	// Sent as text, so that <, > and & reach the server unescaped.
	s.sync(token, `{"device_id":"`+phoneA+`","changes":[`+
		`{"table":"water_logs","id":"w1","updated_at":100,"data":{"ml":250}},`+
		`{"table":"notes","id":"n1","updated_at":101,"deleted":true,"data":{"text":"<b>Tea & toast</b>"}}]}`)
	s.clock.Advance(time.Minute) // the rate limit allows a few exports a minute
	rec = s.get("/v1/export", token)
	expectStatus(t, rec, http.StatusOK)
	want := `{"exported_at":` + strconv.FormatInt(startTime.Add(time.Minute).Unix(), 10) + `,"records":[` +
		`{"table":"water_logs","id":"w1","updated_at":100,"deleted":false,"data":{"ml":250}},` +
		`{"table":"notes","id":"n1","updated_at":101,"deleted":true,"data":{"text":"<b>Tea & toast</b>"}}]}`
	if rec.Body.String() != want {
		t.Errorf("export =\n%s\nwant\n%s", rec.Body, want)
	}
}

// An export larger than one page has every record, in order.
func TestExportManyPages(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken
	const rows = 2_300 // the export reads 1000 rows a page
	for start := 0; start < rows; start += 500 {
		var changes []any
		for i := start; i < min(start+500, rows); i++ {
			changes = append(changes, change("water_logs", fmt.Sprint(i), 100, `{"ml":250}`))
		}
		s.sync(token, map[string]any{"device_id": phoneA, "changes": changes})
	}

	records := decode[exportView](t, s.get("/v1/export", token)).Records
	if len(records) != rows {
		t.Fatalf("export has %d records, want %d", len(records), rows)
	}
	for i, r := range records {
		if r.ID != fmt.Sprint(i) {
			t.Fatalf("record %d is %q, want %q", i, r.ID, fmt.Sprint(i))
		}
	}
}

// heldWriter is a ResponseWriter whose first Write waits until the test
// lets it go, so that an export stays in flight for as long as the test
// needs. started is closed when that first Write arrives.
type heldWriter struct {
	*httptest.ResponseRecorder
	started chan struct{}
	release chan struct{}
	once    sync.Once
}

func newHeldWriter() *heldWriter {
	return &heldWriter{ResponseRecorder: httptest.NewRecorder(), started: make(chan struct{}), release: make(chan struct{})}
}

func (w *heldWriter) Write(b []byte) (int, error) {
	w.once.Do(func() {
		close(w.started)
		<-w.release
	})
	return w.ResponseRecorder.Write(b)
}

func (w *heldWriter) WriteString(s string) (int, error) { return w.Write([]byte(s)) }

// startHeldExport starts an export that stays in flight until release is
// closed, and returns once it is writing.
func (s *server) startHeldExport(token string) (w *heldWriter, done <-chan struct{}) {
	s.t.Helper()
	w = newHeldWriter()
	req := httptest.NewRequest(http.MethodGet, "/v1/export", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		s.handler.ServeHTTP(w, req)
	}()
	select {
	case <-w.started:
	case <-time.After(10 * time.Second):
		s.t.Fatal("the export did not start writing")
	}
	return w, finished
}

// One export per account at a time, two on the whole server at a time, and
// a few per account a minute.
func TestExportLimits(t *testing.T) {
	s := newServer(t)
	a := s.register("a@example.com").AccessToken
	b := s.register("b@example.com").AccessToken
	c := s.register("c@example.com").AccessToken

	heldA, doneA := s.startHeldExport(a)
	defer func() { <-doneA }()
	defer close(heldA.release) // runs before the wait above: deferred calls run last first

	rec := s.get("/v1/export", a)
	expectError(t, rec, http.StatusTooManyRequests, "export_in_progress")
	if rec.Header().Get("Retry-After") == "" {
		t.Error("export_in_progress without Retry-After")
	}

	heldB, doneB := s.startHeldExport(b)
	rec = s.get("/v1/export", c)
	expectError(t, rec, http.StatusTooManyRequests, "server_busy")
	if rec.Header().Get("Retry-After") == "" {
		t.Error("server_busy without Retry-After")
	}
	close(heldB.release)
	<-doneB
	expectStatus(t, heldB.ResponseRecorder, http.StatusOK)

	// With b's export done, c's fits. The refused try counted against c's
	// three a minute, like any request: two more pass, the next waits.
	for i := range 2 {
		if rec := s.get("/v1/export", c); rec.Code != http.StatusOK {
			t.Fatalf("export %d of c: status %d, %s", i+1, rec.Code, rec.Body)
		}
	}
	rec = s.get("/v1/export", c)
	expectError(t, rec, http.StatusTooManyRequests, "rate_limited")
	if got := rec.Header().Get("Retry-After"); got != "20" {
		t.Errorf("Retry-After = %q, want 20 (three a minute)", got)
	}
}

// A push that would take the account past its storage limit is refused
// with 413 and a message the app can show; nothing of it is stored. A push
// that does not make the account bigger still passes.
func TestSyncQuotaExceeded(t *testing.T) {
	// Each row below costs its data, "notes" and its one-letter id twice,
	// and the fixed overhead (see store.SizeOf). The limit holds three
	// rows of 40 bytes of data.
	cost := func(size int) int64 { return int64(size + 2*6 + store.RecordOverheadBytes) }
	s := newServer(t, func(cfg *setup) { cfg.syncer.MaxAccountBytes = 3 * cost(40) })
	token := s.register("raj@example.com").AccessToken
	row := func(id string, size int) map[string]any {
		return change("notes", id, 100, `{"t":"`+strings.Repeat("x", size-8)+`"}`)
	}

	s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{row("a", 40), row("b", 40)}})
	rec := s.post("/v1/sync", token, map[string]any{"device_id": phoneA, "changes": []any{row("c", 10), row("d", 11)}})
	expectError(t, rec, http.StatusRequestEntityTooLarge, "quota_exceeded")
	if msg := decode[errorResponse](t, rec).Error.Message; !strings.Contains(msg, "not saved") {
		t.Errorf("message %q does not say the changes were not saved", msg)
	}
	if n := decode[meView](t, s.get("/v1/me", token)).Records; n != 2 {
		t.Errorf("records = %d, want 2: the refused push stored something", n)
	}

	// Exactly up to the limit fits, and so does an edit of the same size.
	s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{row("c", 20)}})
	edit := row("a", 40)
	edit["updated_at"] = 200
	if res := s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{edit}}); res.Accepted != 1 {
		t.Errorf("an edit that keeps the size: accepted %d", res.Accepted)
	}
}
