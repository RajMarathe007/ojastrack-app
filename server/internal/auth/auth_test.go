package auth

import (
	"context"
	"encoding/base64"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"golang.org/x/crypto/bcrypt"
)

var (
	testSecret = []byte("0123456789abcdef0123456789abcdef")
	testNow    = time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)
)

// newTestService returns a Service without a store, enough for the token
// and password helpers, with the clock fixed at testNow.
func newTestService(t *testing.T) *Service {
	t.Helper()
	s, err := NewService(nil, Config{Secret: testSecret, BcryptCost: bcrypt.MinCost, Now: func() time.Time { return testNow }})
	if err != nil {
		t.Fatalf("NewService: %v", err)
	}
	return s
}

func TestValidEmail(t *testing.T) {
	tests := []struct {
		in, want string
		ok       bool
	}{
		{"a@b.co", "a@b.co", true},
		{"  Raj.M@Example.COM ", "raj.m@example.com", true},
		{"first+tag@sub.example.org", "first+tag@sub.example.org", true},
		{"", "", false},
		{"no-at-sign", "", false},
		{"two@@example.com", "", false},
		{"Raj <raj@example.com>", "", false},
		{"<raj@example.com>", "", false},
		{"raj@", "", false},
		{strings.Repeat("a", 250) + "@b.co", "", false},
	}
	for _, tt := range tests {
		got, err := validEmail(tt.in)
		if tt.ok && (err != nil || got != tt.want) {
			t.Errorf("validEmail(%q) = %q, %v; want %q", tt.in, got, err, tt.want)
		}
		if !tt.ok && !errors.Is(err, ErrInvalidEmail) {
			t.Errorf("validEmail(%q) error = %v, want ErrInvalidEmail", tt.in, err)
		}
	}
}

func TestHashPasswordLength(t *testing.T) {
	tests := []struct {
		name     string
		password string
		ok       bool
	}{
		{"7 bytes", "1234567", false},
		{"8 bytes", "12345678", true},
		{"72 bytes", strings.Repeat("p", 72), true},
		{"73 bytes", strings.Repeat("p", 73), false},
		{"4 characters but 8 bytes", "éééé", true},
		{"24 characters but 96 bytes", strings.Repeat("🙂", 24), false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			hash, err := hashPassword(tt.password, bcrypt.MinCost)
			if !tt.ok {
				if !errors.Is(err, ErrWeakPassword) {
					t.Fatalf("hashPassword error = %v, want ErrWeakPassword", err)
				}
				return
			}
			if err != nil {
				t.Fatalf("hashPassword: %v", err)
			}
			if !passwordMatches([]byte(hash), tt.password) {
				t.Error("the password does not match its own hash")
			}
		})
	}
}

// bcrypt reads only 72 bytes, so a longer password that begins with the
// real one must still be refused.
func TestPasswordMatchesRefusesLongerPassword(t *testing.T) {
	password := strings.Repeat("p", MaxPasswordBytes)
	hash, err := hashPassword(password, bcrypt.MinCost)
	if err != nil {
		t.Fatalf("hashPassword: %v", err)
	}
	if passwordMatches([]byte(hash), password+"extra") {
		t.Error("a 77-byte password matched the hash of its first 72 bytes")
	}
}

func TestCleanDeviceName(t *testing.T) {
	tests := []struct{ in, want string }{
		{"Galaxy S24 Ultra", "Galaxy S24 Ultra"},
		{"  Pixel\x00 9\n ", "Pixel 9"},
		{strings.Repeat("é", 150), strings.Repeat("é", maxDeviceNameRunes)},
		{"", ""},
	}
	for _, tt := range tests {
		if got := cleanDeviceName(tt.in); got != tt.want {
			t.Errorf("cleanDeviceName(%q) = %q, want %q", tt.in, got, tt.want)
		}
	}
}

func TestRefreshTokenFormat(t *testing.T) {
	token := newRefreshToken()
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil || len(raw) != 32 {
		t.Fatalf("token %q: %d bytes, %v; want 32 random bytes in base64url", token, len(raw), err)
	}
	if token == newRefreshToken() {
		t.Error("two refresh tokens are equal")
	}
	if hash := hashToken(token); len(hash) != 64 || hash == token {
		t.Errorf("hashToken = %q, want 64 hex characters", hash)
	}
}

func TestVerifyAccessToken(t *testing.T) {
	s := newTestService(t)
	const userID = "6f1c2a52-8f0e-4a4b-9d59-6a0f4d7d2b11"

	valid, err := s.signAccessToken(userID, testNow)
	if err != nil {
		t.Fatalf("signAccessToken: %v", err)
	}
	got, err := s.VerifyAccessToken(valid)
	if err != nil || got != userID {
		t.Fatalf("VerifyAccessToken(valid) = %q, %v; want %q", got, err, userID)
	}

	// sign builds a token with any method, key and claims.
	sign := func(method jwt.SigningMethod, key any, claims jwt.Claims) string {
		t.Helper()
		token, err := jwt.NewWithClaims(method, claims).SignedString(key)
		if err != nil {
			t.Fatalf("SignedString: %v", err)
		}
		return token
	}
	claims := func(typ string, issued, expires time.Time) accessClaims {
		return accessClaims{Type: typ, RegisteredClaims: jwt.RegisteredClaims{
			Subject: userID, IssuedAt: jwt.NewNumericDate(issued), ExpiresAt: jwt.NewNumericDate(expires),
		}}
	}
	fresh := claims(accessTokenType, testNow, testNow.Add(AccessTokenTTL))

	// A real token whose payload was swapped for one naming another user,
	// keeping the original signature.
	other := fresh
	other.Subject = "00000000-0000-4000-8000-000000000000"
	validParts := strings.Split(valid, ".")
	otherParts := strings.Split(sign(jwt.SigningMethodHS256, []byte("any-other-key-at-least-32-bytes-long"), other), ".")
	tampered := validParts[0] + "." + otherParts[1] + "." + validParts[2]

	tests := []struct {
		name  string
		token string
	}{
		{"empty", ""},
		{"not a JWT", "hello"},
		{"expired", sign(jwt.SigningMethodHS256, testSecret, claims(accessTokenType, testNow.Add(-time.Hour), testNow.Add(-time.Second)))},
		{"issued in the future", sign(jwt.SigningMethodHS256, testSecret, claims(accessTokenType, testNow.Add(time.Hour), testNow.Add(2*time.Hour)))},
		{"no expiry", sign(jwt.SigningMethodHS256, testSecret, accessClaims{Type: accessTokenType, RegisteredClaims: jwt.RegisteredClaims{Subject: userID}})},
		{"wrong type", sign(jwt.SigningMethodHS256, testSecret, claims("refresh", testNow, testNow.Add(AccessTokenTTL)))},
		{"no type", sign(jwt.SigningMethodHS256, testSecret, claims("", testNow, testNow.Add(AccessTokenTTL)))},
		{"other secret", sign(jwt.SigningMethodHS256, []byte("another-secret-of-32-bytes-or-more!"), fresh)},
		{"alg none", sign(jwt.SigningMethodNone, jwt.UnsafeAllowNoneSignatureType, fresh)},
		{"alg HS512 with the right secret", sign(jwt.SigningMethodHS512, testSecret, fresh)},
		{"payload swapped", tampered},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if _, err := s.VerifyAccessToken(tt.token); !errors.Is(err, ErrInvalidAccessToken) {
				t.Errorf("VerifyAccessToken error = %v, want ErrInvalidAccessToken", err)
			}
		})
	}
}

// An address that Register would refuse cannot belong to an account, so
// Login answers ErrInvalidCredentials without asking the database. The test
// service has no store: a lookup would panic.
func TestLoginRefusesImpossibleEmailWithoutLookup(t *testing.T) {
	s := newTestService(t)
	for _, email := range []string{"", "no-at-sign", "raj\x00@example.com", "Raj <raj@example.com>"} {
		if _, err := s.Login(context.Background(), email, "correct horse battery", "Pixel"); !errors.Is(err, ErrInvalidCredentials) {
			t.Errorf("Login(%q) error = %v, want ErrInvalidCredentials", email, err)
		}
	}
}

func TestNewServiceRefusesShortSecret(t *testing.T) {
	if _, err := NewService(nil, Config{Secret: []byte("short")}); err == nil {
		t.Error("NewService accepted a 5-byte secret")
	}
}

// At most MaxConcurrentHashes bcrypt calls run at once. A sign-in that
// finds every slot taken waits, and gives up with ErrBusy when none frees
// in time or its request ends; a password that is refused anyway needs no
// slot.
func TestHashingSlots(t *testing.T) {
	s := newTestService(t) // no store: these calls never reach the database
	ctx := context.Background()
	s.hashWait = 50 * time.Millisecond
	for range MaxConcurrentHashes {
		s.hashSlots <- struct{}{} // every slot taken, as if by other sign-ins
	}

	if _, err := s.Register(ctx, "raj@example.com", "correct horse battery", "Pixel"); !errors.Is(err, ErrBusy) {
		t.Errorf("Register with every slot taken: err = %v, want ErrBusy", err)
	}
	if _, err := s.Login(ctx, "not an email", "correct horse battery", "Pixel"); !errors.Is(err, ErrBusy) {
		t.Errorf("Login with every slot taken: err = %v, want ErrBusy", err)
	}
	if _, err := s.Register(ctx, "raj@example.com", "short", "Pixel"); !errors.Is(err, ErrWeakPassword) {
		t.Errorf("Register with a short password: err = %v, want ErrWeakPassword at once", err)
	}
	cancelled, cancel := context.WithCancel(ctx)
	cancel()
	s.hashWait = 10 * time.Second
	start := time.Now()
	if _, err := s.Login(cancelled, "not an email", "correct horse battery", "Pixel"); !errors.Is(err, ErrBusy) {
		t.Errorf("Login of a cancelled request: err = %v, want ErrBusy", err)
	}
	if waited := time.Since(start); waited > time.Second {
		t.Errorf("a cancelled request waited %v for a slot", waited)
	}

	// A slot that frees while a sign-in waits goes to it, and comes back.
	time.AfterFunc(20*time.Millisecond, func() { <-s.hashSlots })
	if _, err := s.Login(ctx, "not an email", "correct horse battery", "Pixel"); !errors.Is(err, ErrInvalidCredentials) {
		t.Errorf("Login after a slot freed: err = %v, want ErrInvalidCredentials", err)
	}
	select {
	case s.hashSlots <- struct{}{}:
	default:
		t.Error("the check kept its slot after it finished")
	}
}
