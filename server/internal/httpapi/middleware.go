package httpapi

import (
	"context"
	"fmt"
	"log/slog"
	"net/http"
	"runtime/debug"
	"slices"
	"strings"
	"time"

	"github.com/gin-gonic/gin"
)

// Gin middleware is a gin.HandlerFunc that does some work, calls c.Next()
// to run the rest of the chain (the next middleware and finally the
// handler), and can do more work after c.Next() returns. Calling c.Abort
// instead stops the chain: that is how requireUser and rateLimit refuse a
// request.

// userIDKey is where requireUser stores the signed-in user's id.
const userIDKey = "user_id"

// logRequests writes one log line per request, after it is done, with what
// is needed to follow up on a problem and nothing private: no tokens, no
// bodies, no emails.
func logRequests(logger *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		start := time.Now()
		c.Next()

		path, status := c.Request.URL.Path, c.Writer.Status()
		// Render checks /healthz every few seconds; logging each check
		// would bury everything else.
		if path == "/healthz" && status == http.StatusOK {
			return
		}

		attrs := []slog.Attr{
			slog.String("method", c.Request.Method),
			slog.String("path", path),
			slog.Int("status", status),
			slog.Duration("duration", time.Since(start)),
			slog.String("ip", c.ClientIP()),
		}
		if userID := c.GetString(userIDKey); userID != "" {
			attrs = append(attrs, slog.String("user_id", userID))
		}
		level := slog.LevelInfo
		// An attached error is a failure even under a 200: an export that
		// broke off after its first records had already sent that status.
		if status >= http.StatusInternalServerError || len(c.Errors) > 0 {
			level = slog.LevelError
		}
		if err := c.Errors.Last(); err != nil {
			attrs = append(attrs, slog.String("error", err.Error()))
		}
		logger.LogAttrs(c.Request.Context(), level, "request", attrs...)
	}
}

// recoverPanics turns a panic in a handler into a 500 response, so one bad
// request cannot crash the server for everyone. The stack trace goes to the
// log, never to the client.
func recoverPanics(logger *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		defer func() {
			rec := recover()
			if rec == nil {
				return
			}
			if rec == http.ErrAbortHandler {
				// A deliberate abort: net/http handles it by closing the
				// connection quietly.
				panic(rec)
			}
			logger.ErrorContext(c.Request.Context(), "panic", "panic", rec, "stack", string(debug.Stack()))
			if c.Writer.Written() {
				return // too late to send an error; the client gets a broken response
			}
			fail(c, fmt.Errorf("panic: %v", rec))
		}()
		c.Next()
	}
}

// cors lets web pages from the allowed origins call the API from a browser.
// The Android app does not need it; the app's web preview in Chrome does.
// Requests carry a bearer token, not cookies, so allowing every origin ("*")
// cannot be used to act on someone's behalf.
func cors(origins []string) gin.HandlerFunc {
	allowAll := slices.Contains(origins, "*")
	return func(c *gin.Context) {
		origin := c.GetHeader("Origin")
		if origin != "" && (allowAll || slices.Contains(origins, origin)) {
			h := c.Writer.Header()
			if allowAll {
				h.Set("Access-Control-Allow-Origin", "*")
			} else {
				h.Set("Access-Control-Allow-Origin", origin)
				h.Add("Vary", "Origin")
			}
			h.Set("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
			h.Set("Access-Control-Allow-Headers", "Authorization, Content-Type")
			h.Set("Access-Control-Expose-Headers", "Retry-After")
			h.Set("Access-Control-Max-Age", "600")
		}
		// A preflight asks whether the real request may be sent; the
		// headers above are the whole answer.
		if c.Request.Method == http.MethodOptions && c.GetHeader("Access-Control-Request-Method") != "" {
			c.AbortWithStatus(http.StatusNoContent)
			return
		}
		c.Next()
	}
}

// withTimeout gives each request a deadline. Handlers pass the request's
// context to every database call, so a query still running at the deadline
// is cancelled instead of tying up a connection.
func withTimeout(d time.Duration) gin.HandlerFunc {
	return func(c *gin.Context) {
		ctx, cancel := context.WithTimeout(c.Request.Context(), d)
		defer cancel()
		c.Request = c.Request.WithContext(ctx)
		c.Next()
	}
}

// requireUser lets a request through only with a valid access token in the
// header "Authorization: Bearer <token>", and stores the user's id for the
// handler.
func (h *handler) requireUser(c *gin.Context) {
	scheme, token, found := strings.Cut(c.GetHeader("Authorization"), " ")
	if !found || !strings.EqualFold(scheme, "Bearer") || token == "" {
		fail(c, errUnauthorized)
		return
	}
	userID, err := h.auth.VerifyAccessToken(token)
	if err != nil {
		fail(c, err)
		return
	}
	c.Set(userIDKey, userID)
	c.Next()
}

// currentUserID returns the id requireUser stored.
func currentUserID(c *gin.Context) string { return c.GetString(userIDKey) }
