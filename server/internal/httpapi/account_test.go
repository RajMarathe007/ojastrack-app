package httpapi_test

import (
	"context"
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

func TestHealthz(t *testing.T) {
	s := newServer(t)
	rec := s.get("/healthz", "")
	expectStatus(t, rec, http.StatusOK)
	body := decode[map[string]any](t, rec)
	if body["status"] != "ok" || body["time"] != float64(startTime.Unix()) {
		t.Errorf("healthz = %v, want status ok and time %d", body, startTime.Unix())
	}
}

// meView reads GET /v1/me.
type meView struct {
	ID         string `json:"id"`
	Email      string `json:"email"`
	CreatedAt  int64  `json:"created_at"`
	Records    int64  `json:"records"`
	LastSyncAt *int64 `json:"last_sync_at"`
}

func TestMe(t *testing.T) {
	s := newServer(t)
	session := s.register("raj@example.com")

	rec := s.get("/v1/me", session.AccessToken)
	expectStatus(t, rec, http.StatusOK)
	if raw := decode[map[string]any](t, rec); raw["last_sync_at"] != nil {
		t.Errorf("last_sync_at = %v before any sync, want null", raw["last_sync_at"])
	}
	me := decode[meView](t, rec)
	if me.ID != session.User.ID || me.Email != "raj@example.com" || me.CreatedAt != startTime.Unix() || me.Records != 0 {
		t.Errorf("me = %+v", me)
	}

	s.clock.Advance(time.Minute)
	s.sync(session.AccessToken, map[string]any{"device_id": phoneA, "changes": []any{
		change("water_logs", "w1", 100, `{"ml":250}`),
		change("water_logs", "w2", 100, `{"ml":500}`),
		deletion("meals", "m1", 100),
	}})

	me = decode[meView](t, s.get("/v1/me", session.AccessToken))
	if me.Records != 3 {
		t.Errorf("records = %d, want 3 (deleted rows count too)", me.Records)
	}
	if want := startTime.Add(time.Minute).Unix(); me.LastSyncAt == nil || *me.LastSyncAt != want {
		t.Errorf("last_sync_at = %v, want %d", me.LastSyncAt, want)
	}
}

func TestDeleteMe(t *testing.T) {
	s := newServer(t)
	session := s.register("raj@example.com")
	other := s.register("other@example.com")
	for _, sess := range []string{session.AccessToken, other.AccessToken} {
		s.sync(sess, map[string]any{"device_id": phoneA, "changes": []any{change("water_logs", "w1", 100, `{"ml":250}`)}})
	}

	rec := s.do(request{method: http.MethodDelete, path: "/v1/me", token: session.AccessToken})
	expectStatus(t, rec, http.StatusNoContent)

	// The records are gone from the database, not just hidden.
	if n, err := s.store.CountRecords(context.Background(), session.User.ID); err != nil || n != 0 {
		t.Errorf("records left after delete = %d, %v; want 0", n, err)
	}
	// The access token is still a valid JWT for a few minutes, but its
	// account no longer exists.
	expectError(t, s.get("/v1/me", session.AccessToken), http.StatusUnauthorized, "unauthorized")
	expectError(t, s.get("/v1/export", session.AccessToken), http.StatusUnauthorized, "unauthorized")
	expectError(t, s.post("/v1/sync", session.AccessToken, map[string]any{"device_id": phoneA}), http.StatusUnauthorized, "unauthorized")
	expectError(t, s.do(request{method: http.MethodDelete, path: "/v1/me", token: session.AccessToken}), http.StatusUnauthorized, "unauthorized")
	// The tokens and the password are gone with it.
	expectError(t, s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": session.RefreshToken}), http.StatusUnauthorized, "invalid_token")
	expectError(t, s.post("/v1/auth/login", "", map[string]string{"email": "raj@example.com", "password": testPassword}), http.StatusUnauthorized, "invalid_credentials")

	// Other accounts are untouched.
	if me := decode[meView](t, s.get("/v1/me", other.AccessToken)); me.Records != 1 {
		t.Errorf("the other account has %d records, want 1", me.Records)
	}

	// The email can be used again, for a fresh, empty account.
	again := s.register("raj@example.com")
	if again.User.ID == session.User.ID {
		t.Error("the new account reuses the deleted account's id")
	}
	if export := decode[exportView](t, s.get("/v1/export", again.AccessToken)); len(export.Records) != 0 {
		t.Errorf("the new account exports %d records, want 0", len(export.Records))
	}
}

// exportView reads GET /v1/export.
type exportView struct {
	ExportedAt int64           `json:"exported_at"`
	Records    []syncer.Change `json:"records"`
}

func TestExport(t *testing.T) {
	s := newServer(t)
	session := s.register("raj@example.com")
	other := s.register("other@example.com")

	s.sync(session.AccessToken, map[string]any{"device_id": phoneA, "changes": []any{
		change("water_logs", "w1", 100, `{"ml":250}`),
		change("meals", "m1", 100, `{"name":"Oats","protein_g":12}`),
	}})
	s.sync(session.AccessToken, map[string]any{"device_id": phoneB, "changes": []any{deletion("meals", "m1", 200)}})
	s.sync(other.AccessToken, map[string]any{"device_id": phoneC, "changes": []any{change("water_logs", "x", 100, `{"ml":1}`)}})

	s.clock.Advance(10 * time.Minute) // the access token lasts 15
	rec := s.get("/v1/export", session.AccessToken)
	expectStatus(t, rec, http.StatusOK)
	export := decode[exportView](t, rec)
	if export.ExportedAt != startTime.Add(10*time.Minute).Unix() {
		t.Errorf("exported_at = %d", export.ExportedAt)
	}
	want := []syncer.Change{
		{Table: "water_logs", ID: "w1", UpdatedAt: 100, Data: json.RawMessage(`{"ml":250}`)},
		{Table: "meals", ID: "m1", UpdatedAt: 200, Deleted: true, Data: json.RawMessage(`{"deleted_at":200}`)},
	}
	if len(export.Records) != len(want) {
		t.Fatalf("export has %d records, want %d: %+v", len(export.Records), len(want), export.Records)
	}
	for i, got := range export.Records {
		w := want[i]
		if got.Table != w.Table || got.ID != w.ID || got.UpdatedAt != w.UpdatedAt || got.Deleted != w.Deleted || string(got.Data) != string(w.Data) {
			t.Errorf("record %d = %+v (data %s), want %+v (data %s)", i, got, got.Data, w, w.Data)
		}
	}
}

func TestUnknownRoutes(t *testing.T) {
	s := newServer(t)
	expectError(t, s.get("/v1/nothing-here", ""), http.StatusNotFound, "not_found")

	rec := s.do(request{method: http.MethodPut, path: "/v1/sync"})
	expectError(t, rec, http.StatusMethodNotAllowed, "method_not_allowed")
	if allow := rec.Header().Get("Allow"); allow != http.MethodPost {
		t.Errorf("Allow = %q, want POST", allow)
	}
}

func TestCORS(t *testing.T) {
	s := newServer(t)

	preflight := s.do(request{method: http.MethodOptions, path: "/v1/sync", header: map[string]string{
		"Origin":                         "http://localhost:5000",
		"Access-Control-Request-Method":  "POST",
		"Access-Control-Request-Headers": "authorization, content-type",
	}})
	expectStatus(t, preflight, http.StatusNoContent)
	h := preflight.Header()
	if h.Get("Access-Control-Allow-Origin") != "*" || h.Get("Access-Control-Allow-Headers") == "" || h.Get("Access-Control-Allow-Methods") == "" {
		t.Errorf("preflight headers = %v", h)
	}

	rec := s.do(request{method: http.MethodGet, path: "/healthz", header: map[string]string{"Origin": "http://localhost:5000"}})
	expectStatus(t, rec, http.StatusOK)
	if rec.Header().Get("Access-Control-Allow-Origin") != "*" {
		t.Error("a normal request from a browser gets no Access-Control-Allow-Origin")
	}
}
