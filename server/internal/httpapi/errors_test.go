package httpapi

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gin-gonic/gin"

	"github.com/RajMarathe007/ojastrack-app/server/internal/auth"
	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// Errors that mean "try again soon" become 429 with a Retry-After header,
// which the app reads as "wait, then retry" rather than as a refusal.
func TestBusyErrorsAskToRetry(t *testing.T) {
	gin.SetMode(gin.TestMode)
	tests := []struct {
		name      string
		err       error
		code      string
		wantRetry string
	}{
		{"every sync slot taken", fmt.Errorf("sync: %w", syncer.ErrBusy), "server_busy", "2"},
		{"every hashing slot taken", fmt.Errorf("login: %w", auth.ErrBusy), "server_busy", "5"},
		{"rate limited for a fraction of a second", rateLimited(300 * time.Millisecond), "rate_limited", "1"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			c, _ := gin.CreateTestContext(rec)
			fail(c, tt.err)
			if rec.Code != http.StatusTooManyRequests {
				t.Errorf("status = %d, want 429", rec.Code)
			}
			if got := rec.Header().Get("Retry-After"); got != tt.wantRetry {
				t.Errorf("Retry-After = %q, want %q", got, tt.wantRetry)
			}
			if got := toAPIError(tt.err).code; got != tt.code {
				t.Errorf("code = %q, want %q", got, tt.code)
			}
		})
	}
}
