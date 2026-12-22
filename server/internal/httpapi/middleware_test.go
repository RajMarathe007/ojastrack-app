package httpapi

import (
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gin-gonic/gin"
)

func TestRecoverPanicsAnswersWithJSON(t *testing.T) {
	gin.SetMode(gin.TestMode)
	r := gin.New()
	r.Use(recoverPanics(slog.New(slog.DiscardHandler)))
	r.GET("/boom", func(*gin.Context) { panic("something broke") })

	rec := httptest.NewRecorder()
	r.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/boom", nil))

	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("status = %d, want 500", rec.Code)
	}
	var body errorBody
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || body.Error.Code != "internal_error" {
		t.Fatalf("body = %s, want the internal_error shape", rec.Body)
	}
}

func TestKeyedLimiterForgetsIdleKeys(t *testing.T) {
	now := time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)
	l := newKeyedLimiter(10, func() time.Time { return now })

	for range 10 {
		if ok, _ := l.allow("a"); !ok {
			t.Fatal("a request within the burst was refused")
		}
	}
	if ok, wait := l.allow("a"); ok || wait != 6*time.Second {
		t.Fatalf("11th request: ok %v, wait %v; want refused with 6s to wait", ok, wait)
	}
	l.allow("b")

	// After a quiet minute both buckets are full again, so they are
	// dropped on the next request, which starts a fresh bucket.
	now = now.Add(limiterIdleTime)
	if ok, _ := l.allow("c"); !ok {
		t.Fatal("a new key was refused")
	}
	if len(l.buckets) != 1 {
		t.Errorf("buckets after the sweep = %d, want 1 (only c)", len(l.buckets))
	}
}
