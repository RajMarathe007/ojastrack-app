package httpapi_test

import (
	"encoding/base64"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
)

func TestRegister(t *testing.T) {
	s := newServer(t)
	s.register("taken@example.com")

	tests := []struct {
		name     string
		email    string
		password string
		status   int
		code     string // expected error code; empty for success
	}{
		{"new account", "new@example.com", testPassword, http.StatusCreated, ""},
		{"email is trimmed and lower-cased", "  Mixed.Case@Example.COM ", testPassword, http.StatusCreated, ""},
		{"same email in other case is taken", "TAKEN@example.com", testPassword, http.StatusConflict, "email_taken"},
		{"same email with spaces is taken", " taken@example.com ", testPassword, http.StatusConflict, "email_taken"},
		{"empty email", "", testPassword, http.StatusBadRequest, "invalid_email"},
		{"no domain", "someone@", testPassword, http.StatusBadRequest, "invalid_email"},
		{"display name", "Raj <raj@example.com>", testPassword, http.StatusBadRequest, "invalid_email"},
		{"7-byte password", "short@example.com", "1234567", http.StatusBadRequest, "weak_password"},
		{"8-byte password", "eight@example.com", "12345678", http.StatusCreated, ""},
		{"72-byte password", "long@example.com", strings.Repeat("p", 72), http.StatusCreated, ""},
		{"73-byte password", "toolong@example.com", strings.Repeat("p", 73), http.StatusBadRequest, "weak_password"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := s.post("/v1/auth/register", "", map[string]string{"email": tt.email, "password": tt.password, "device_name": "Galaxy S24 Ultra"})
			if tt.code != "" {
				expectError(t, rec, tt.status, tt.code)
				return
			}
			expectStatus(t, rec, tt.status)
		})
		s.clock.Advance(time.Minute) // stay under the auth rate limit
	}
}

func TestRegisterReturnsSession(t *testing.T) {
	s := newServer(t)
	session := s.register("  Raj@Example.com ")

	if session.User.Email != "raj@example.com" {
		t.Errorf("email = %q, want it trimmed and lower-cased", session.User.Email)
	}
	if _, err := uuid.Parse(session.User.ID); err != nil {
		t.Errorf("user id %q is not a UUID", session.User.ID)
	}
	if session.User.CreatedAt != startTime.Unix() {
		t.Errorf("created_at = %d, want %d", session.User.CreatedAt, startTime.Unix())
	}
	if session.ExpiresIn != 900 {
		t.Errorf("expires_in = %d, want 900", session.ExpiresIn)
	}
	if raw, err := base64.RawURLEncoding.DecodeString(session.RefreshToken); err != nil || len(raw) != 32 {
		t.Errorf("refresh token %q is not 32 bytes of base64url", session.RefreshToken)
	}

	// The access token is an HS256 JWT with exactly the contract's claims.
	claims := jwt.MapClaims{}
	token, err := jwt.ParseWithClaims(session.AccessToken, claims,
		func(*jwt.Token) (any, error) { return []byte(testSecret), nil },
		jwt.WithTimeFunc(s.clock.Now))
	if err != nil {
		t.Fatalf("parsing the access token: %v", err)
	}
	if token.Method != jwt.SigningMethodHS256 {
		t.Errorf("alg = %s, want HS256", token.Method.Alg())
	}
	want := jwt.MapClaims{
		"sub": session.User.ID,
		"typ": "access",
		"iat": float64(startTime.Unix()),
		"exp": float64(startTime.Add(15 * time.Minute).Unix()),
	}
	if len(claims) != len(want) {
		t.Errorf("claims = %v, want %v", claims, want)
	}
	for k, v := range want {
		if claims[k] != v {
			t.Errorf("claim %s = %v, want %v", k, claims[k], v)
		}
	}
}

func TestLogin(t *testing.T) {
	s := newServer(t)
	s.register("raj@example.com")

	tests := []struct {
		name     string
		email    string
		password string
		code     string // expected error code; empty for success
	}{
		{"right password", "raj@example.com", testPassword, ""},
		{"email in other case with spaces", " RAJ@example.com ", testPassword, ""},
		{"wrong password", "raj@example.com", "wrong password", "invalid_credentials"},
		{"unknown email", "nobody@example.com", testPassword, "invalid_credentials"},
		{"right password plus more", "raj@example.com", testPassword + strings.Repeat("x", 60), "invalid_credentials"},
		{"empty", "", "", "invalid_credentials"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := s.post("/v1/auth/login", "", map[string]string{"email": tt.email, "password": tt.password, "device_name": "Pixel"})
			if tt.code != "" {
				expectError(t, rec, http.StatusUnauthorized, tt.code)
				return
			}
			expectStatus(t, rec, http.StatusOK)
			if session := decode[sessionView](t, rec); session.User.Email != "raj@example.com" || session.AccessToken == "" || session.RefreshToken == "" {
				t.Errorf("login returned %+v", session)
			}
		})
		s.clock.Advance(time.Minute) // stay under the auth rate limit
	}
}

// sessionView reads the parts of a session the tests look at.
type sessionView struct {
	User struct {
		Email string `json:"email"`
	} `json:"user"`
	AccessToken  string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
}

// A wrong password and an unknown email must look exactly alike.
func TestLoginDoesNotRevealWhichEmailsExist(t *testing.T) {
	s := newServer(t)
	s.register("raj@example.com")

	wrongPassword := s.post("/v1/auth/login", "", map[string]string{"email": "raj@example.com", "password": "wrong password"})
	unknownEmail := s.post("/v1/auth/login", "", map[string]string{"email": "nobody@example.com", "password": "wrong password"})
	if wrongPassword.Code != unknownEmail.Code || wrongPassword.Body.String() != unknownEmail.Body.String() {
		t.Errorf("responses differ:\n%d %s\n%d %s", wrongPassword.Code, wrongPassword.Body, unknownEmail.Code, unknownEmail.Body)
	}
}

func TestRefreshRotatesBothTokens(t *testing.T) {
	s := newServer(t)
	first := s.register("raj@example.com")

	s.clock.Advance(time.Second) // a new iat, so the new access token differs
	rec := s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": first.RefreshToken})
	expectStatus(t, rec, http.StatusOK)
	second := decode[sessionView](t, rec)
	if second.AccessToken == first.AccessToken || second.RefreshToken == first.RefreshToken {
		t.Fatal("refresh must return a new access token and a new refresh token")
	}
	if second.User.Email != "raj@example.com" {
		t.Errorf("user email = %q", second.User.Email)
	}
	expectStatus(t, s.get("/v1/me", second.AccessToken), http.StatusOK)

	// The new refresh token works in turn.
	rec = s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": second.RefreshToken})
	expectStatus(t, rec, http.StatusOK)
}

// Presenting a refresh token that was already exchanged ends the whole
// sign-in: the reused token and every newer token of its family stop
// working.
func TestRefreshReuseRevokesFamily(t *testing.T) {
	s := newServer(t)
	first := s.register("raj@example.com")
	other := s.login("raj@example.com") // a second sign-in, on another phone

	rec := s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": first.RefreshToken})
	expectStatus(t, rec, http.StatusOK)
	second := decode[sessionView](t, rec)

	// The old token comes back: someone copied it.
	rec = s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": first.RefreshToken})
	expectError(t, rec, http.StatusUnauthorized, "token_reused")

	// The family is revoked, so the legitimate newer token is dead too.
	rec = s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": second.RefreshToken})
	expectError(t, rec, http.StatusUnauthorized, "invalid_token")

	// Reusing the old token again still reports reuse.
	rec = s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": first.RefreshToken})
	expectError(t, rec, http.StatusUnauthorized, "token_reused")

	// The other sign-in is a different family and keeps working.
	rec = s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": other.RefreshToken})
	expectStatus(t, rec, http.StatusOK)
}

func TestRefreshRejectsBadTokens(t *testing.T) {
	tests := []struct {
		name string
		// token returns the refresh token to present, after any setup.
		token func(s *server, session sessionView) string
	}{
		{"unknown", func(*server, sessionView) string { return "bm90LWEtcmVhbC10b2tlbg" }},
		{"empty", func(*server, sessionView) string { return "" }},
		{"expired after 60 days", func(s *server, session sessionView) string {
			s.clock.Advance(60*24*time.Hour + time.Second)
			return session.RefreshToken
		}},
		{"logged out", func(s *server, session sessionView) string {
			expectStatus(s.t, s.post("/v1/auth/logout", "", map[string]string{"refresh_token": session.RefreshToken}), http.StatusNoContent)
			return session.RefreshToken
		}},
		{"account deleted", func(s *server, session sessionView) string {
			expectStatus(s.t, s.do(request{method: http.MethodDelete, path: "/v1/me", token: session.AccessToken}), http.StatusNoContent)
			return session.RefreshToken
		}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			s := newServer(t)
			registered := s.register("raj@example.com")
			session := sessionView{AccessToken: registered.AccessToken, RefreshToken: registered.RefreshToken}

			rec := s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": tt.token(s, session)})
			expectError(t, rec, http.StatusUnauthorized, "invalid_token")
		})
	}
}

func TestRefreshJustBeforeExpiry(t *testing.T) {
	s := newServer(t)
	session := s.register("raj@example.com")
	s.clock.Advance(60*24*time.Hour - time.Second)
	expectStatus(t, s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": session.RefreshToken}), http.StatusOK)
}

func TestLogout(t *testing.T) {
	s := newServer(t)
	session := s.register("raj@example.com")
	other := s.login("raj@example.com")

	logout := func(token string) {
		t.Helper()
		rec := s.post("/v1/auth/logout", "", map[string]string{"refresh_token": token})
		expectStatus(t, rec, http.StatusNoContent)
		if rec.Body.Len() != 0 {
			t.Errorf("204 response has a body: %q", rec.Body.String())
		}
	}
	logout(session.RefreshToken)
	logout(session.RefreshToken) // twice is fine
	logout("never-issued")       // unknown is fine
	logout("")

	rec := s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": session.RefreshToken})
	expectError(t, rec, http.StatusUnauthorized, "invalid_token")

	// Logging out one sign-in leaves the other alone.
	expectStatus(t, s.post("/v1/auth/refresh", "", map[string]string{"refresh_token": other.RefreshToken}), http.StatusOK)
}

func TestAuthBodies(t *testing.T) {
	s := newServer(t)
	tests := []struct {
		name   string
		body   string
		status int
		code   string
	}{
		{"empty body", "", http.StatusBadRequest, "invalid_json"},
		{"not JSON", "email=a@b.co", http.StatusBadRequest, "invalid_json"},
		{"an array", `[]`, http.StatusBadRequest, "invalid_json"},
		{"cut short", `{"email": "a@b.co"`, http.StatusBadRequest, "invalid_json"},
		{"wrong type", `{"email": 42}`, http.StatusBadRequest, "invalid_json"},
		{"two objects", `{"email": "a@b.co"} {}`, http.StatusBadRequest, "invalid_json"},
		{"too large", `{"device_name": "` + strings.Repeat("x", 70_000) + `"}`, http.StatusRequestEntityTooLarge, "body_too_large"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			expectError(t, s.post("/v1/auth/register", "", tt.body), tt.status, tt.code)
		})
		s.clock.Advance(time.Minute) // stay under the auth rate limit
	}
}

func TestUnauthorized(t *testing.T) {
	s := newServer(t)
	session := s.register("raj@example.com")

	forged := func(method jwt.SigningMethod, key any) string {
		claims := jwt.MapClaims{"sub": session.User.ID, "typ": "access", "iat": startTime.Unix(), "exp": startTime.Add(time.Hour).Unix()}
		token, err := jwt.NewWithClaims(method, claims).SignedString(key)
		if err != nil {
			t.Fatalf("SignedString: %v", err)
		}
		return token
	}

	tests := []struct {
		name   string
		header string // the whole Authorization header
	}{
		{"no header", ""},
		{"no scheme", session.AccessToken},
		{"basic scheme", "Basic " + session.AccessToken},
		{"empty bearer", "Bearer "},
		{"garbage", "Bearer not-a-token"},
		{"refresh token instead", "Bearer " + session.RefreshToken},
		{"alg none", "Bearer " + forged(jwt.SigningMethodNone, jwt.UnsafeAllowNoneSignatureType)},
		{"HS512", "Bearer " + forged(jwt.SigningMethodHS512, []byte(testSecret))},
		{"other secret", "Bearer " + forged(jwt.SigningMethodHS256, []byte("some-other-secret-of-32-bytes-or-more"))},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := s.do(request{method: http.MethodGet, path: "/v1/me", header: map[string]string{"Authorization": tt.header}})
			expectError(t, rec, http.StatusUnauthorized, "unauthorized")
		})
	}

	t.Run("lower-case bearer scheme works", func(t *testing.T) {
		rec := s.do(request{method: http.MethodGet, path: "/v1/me", header: map[string]string{"Authorization": "bearer " + session.AccessToken}})
		expectStatus(t, rec, http.StatusOK)
	})

	t.Run("expired after 15 minutes", func(t *testing.T) {
		s.clock.Advance(15*time.Minute + time.Second)
		expectError(t, s.get("/v1/me", session.AccessToken), http.StatusUnauthorized, "unauthorized")
	})
}
