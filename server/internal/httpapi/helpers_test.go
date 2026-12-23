package httpapi_test

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"github.com/gin-gonic/gin"
	"golang.org/x/crypto/bcrypt"

	"github.com/RajMarathe007/ojastrack-app/server/internal/auth"
	"github.com/RajMarathe007/ojastrack-app/server/internal/httpapi"
	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

func TestMain(m *testing.M) {
	gin.SetMode(gin.TestMode) // keeps Gin's debug messages out of test output
	os.Exit(m.Run())
}

const (
	testPassword = "correct horse battery"
	testSecret   = "a-test-secret-of-at-least-32-bytes"

	// Device ids for sync tests.
	phoneA = "11111111-1111-4111-8111-111111111111"
	phoneB = "22222222-2222-4222-8222-222222222222"
	phoneC = "33333333-3333-4333-8333-333333333333"
)

// startTime is where every test's clock starts.
var startTime = time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)

// clock is a fake clock that tests move forward by hand, to expire tokens
// or refill rate limits without waiting.
type clock struct {
	mu  sync.Mutex
	now time.Time
}

func (c *clock) Now() time.Time {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.now
}

func (c *clock) Advance(d time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.now = c.now.Add(d)
}

// server is the API over its own SQLite file in a temporary folder, the
// way main builds it, but with a fake clock and fast password hashing.
type server struct {
	t       *testing.T
	handler http.Handler
	clock   *clock
	store   *store.Store
}

// setup is what newServer builds the server from. Tests that need other
// settings pass functions that change it.
type setup struct {
	syncer syncer.Config
	router httpapi.Options
}

func newServer(t *testing.T, changes ...func(*setup)) *server {
	t.Helper()
	st, err := store.Open("", filepath.Join(t.TempDir(), "test.db"))
	if err != nil {
		t.Fatalf("store.Open: %v", err)
	}
	// Close before the temporary folder is removed: Windows cannot delete
	// an open file. Cleanups run last-registered first.
	t.Cleanup(func() { st.Close() })
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("Migrate: %v", err)
	}

	clk := &clock{now: startTime}
	authService, err := auth.NewService(st, auth.Config{
		Secret:     []byte(testSecret),
		BcryptCost: bcrypt.MinCost,
		Now:        clk.Now,
	})
	if err != nil {
		t.Fatalf("auth.NewService: %v", err)
	}
	cfg := setup{
		syncer: syncer.Config{Now: clk.Now},
		router: httpapi.Options{
			Auth:        authService,
			Store:       st,
			Logger:      slog.New(slog.DiscardHandler),
			CORSOrigins: []string{"*"},
			Now:         clk.Now,
		},
	}
	for _, change := range changes {
		change(&cfg)
	}
	cfg.router.Syncer = syncer.New(st, cfg.syncer)
	handler := httpapi.New(cfg.router)
	return &server{t: t, handler: handler, clock: clk, store: st}
}

// request describes one call to the API.
type request struct {
	method string
	path   string
	token  string            // access token for the Authorization header
	body   any               // nil, a string sent as it is, or a value sent as JSON
	ip     string            // the caller's address; empty means 192.0.2.1
	header map[string]string // extra headers
}

// do sends r through the handler and returns the recorded response.
func (s *server) do(r request) *httptest.ResponseRecorder {
	s.t.Helper()
	var body io.Reader
	switch b := r.body.(type) {
	case nil:
	case string:
		body = bytes.NewBufferString(b)
	default:
		encoded, err := json.Marshal(b)
		if err != nil {
			s.t.Fatalf("encoding the request body: %v", err)
		}
		body = bytes.NewReader(encoded)
	}

	req := httptest.NewRequest(r.method, r.path, body)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if r.token != "" {
		req.Header.Set("Authorization", "Bearer "+r.token)
	}
	if r.ip != "" {
		req.RemoteAddr = r.ip + ":40000"
	}
	for k, v := range r.header {
		req.Header.Set(k, v)
	}
	rec := httptest.NewRecorder()
	s.handler.ServeHTTP(rec, req)
	return rec
}

func (s *server) post(path, token string, body any) *httptest.ResponseRecorder {
	s.t.Helper()
	return s.do(request{method: http.MethodPost, path: path, token: token, body: body})
}

func (s *server) get(path, token string) *httptest.ResponseRecorder {
	s.t.Helper()
	return s.do(request{method: http.MethodGet, path: path, token: token})
}

// register creates an account on device "Test phone" and returns its session.
func (s *server) register(email string) auth.Session {
	s.t.Helper()
	rec := s.post("/v1/auth/register", "", map[string]string{"email": email, "password": testPassword, "device_name": "Test phone"})
	expectStatus(s.t, rec, http.StatusCreated)
	return decode[auth.Session](s.t, rec)
}

// login signs in to an existing account and returns the session.
func (s *server) login(email string) auth.Session {
	s.t.Helper()
	rec := s.post("/v1/auth/login", "", map[string]string{"email": email, "password": testPassword, "device_name": "Second phone"})
	expectStatus(s.t, rec, http.StatusOK)
	return decode[auth.Session](s.t, rec)
}

// sync posts a sync request that must succeed and returns the result.
func (s *server) sync(token string, body any) syncer.Result {
	s.t.Helper()
	rec := s.post("/v1/sync", token, body)
	expectStatus(s.t, rec, http.StatusOK)
	return decode[syncer.Result](s.t, rec)
}

// change builds one change as the app sends it.
func change(table, id string, updatedAt int64, data string) map[string]any {
	return map[string]any{"table": table, "id": id, "updated_at": updatedAt, "deleted": false, "data": json.RawMessage(data)}
}

// deletion builds a soft delete as the app sends it.
func deletion(table, id string, updatedAt int64) map[string]any {
	c := change(table, id, updatedAt, `{"deleted_at":`+jsonNumber(updatedAt)+`}`)
	c["deleted"] = true
	return c
}

func jsonNumber(n int64) string {
	b, _ := json.Marshal(n)
	return string(b)
}

// decode reads the response body as JSON into a T.
func decode[T any](t *testing.T, rec *httptest.ResponseRecorder) T {
	t.Helper()
	var v T
	if err := json.Unmarshal(rec.Body.Bytes(), &v); err != nil {
		t.Fatalf("decoding the response %q: %v", rec.Body.String(), err)
	}
	return v
}

func expectStatus(t *testing.T, rec *httptest.ResponseRecorder, status int) {
	t.Helper()
	if rec.Code != status {
		t.Fatalf("status = %d, want %d; body: %s", rec.Code, status, rec.Body.String())
	}
}

// errorResponse is the contract's error shape.
type errorResponse struct {
	Error struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

// expectError checks the status and the error code, and that the message
// is a non-empty sentence.
func expectError(t *testing.T, rec *httptest.ResponseRecorder, status int, code string) {
	t.Helper()
	expectStatus(t, rec, status)
	body := decode[errorResponse](t, rec)
	if body.Error.Code != code {
		t.Fatalf("error code = %q, want %q; message: %s", body.Error.Code, code, body.Error.Message)
	}
	if body.Error.Message == "" {
		t.Fatalf("error %q has no message", code)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/json; charset=utf-8" {
		t.Fatalf("Content-Type = %q, want JSON", ct)
	}
}
