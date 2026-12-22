package auth

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"

	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
)

// accessTokenType is the "typ" claim of access tokens. Checking it means a
// token made for some other purpose with the same key can never pass as an
// access token.
const accessTokenType = "access"

// accessClaims are the claims inside an access token: sub (the user id),
// typ, iat and exp.
type accessClaims struct {
	Type string `json:"typ"`
	jwt.RegisteredClaims
}

// signAccessToken returns a signed access token for userID, valid for
// AccessTokenTTL from now.
func (s *Service) signAccessToken(userID string, now time.Time) (string, error) {
	claims := accessClaims{
		Type: accessTokenType,
		RegisteredClaims: jwt.RegisteredClaims{
			Subject:   userID,
			IssuedAt:  jwt.NewNumericDate(now),
			ExpiresAt: jwt.NewNumericDate(now.Add(AccessTokenTTL)),
		},
	}
	signed, err := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString(s.secret)
	if err != nil {
		return "", fmt.Errorf("sign access token: %w", err)
	}
	return signed, nil
}

// VerifyAccessToken checks an access token's signature, type and expiry and
// returns the user id inside it. Every failure wraps ErrInvalidAccessToken.
func (s *Service) VerifyAccessToken(token string) (string, error) {
	var claims accessClaims
	_, err := jwt.ParseWithClaims(token, &claims,
		func(*jwt.Token) (any, error) { return s.secret, nil },
		// Accept HS256 and nothing else. A JWT names its own algorithm in
		// its header; without this check, a forged token could pick "none"
		// and skip the signature altogether.
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithExpirationRequired(),
		jwt.WithIssuedAt(),
		jwt.WithTimeFunc(s.now),
	)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrInvalidAccessToken, err)
	}
	if claims.Type != accessTokenType || claims.Subject == "" {
		return "", fmt.Errorf("%w: not an access token", ErrInvalidAccessToken)
	}
	return claims.Subject, nil
}

// createRefreshToken stores a new refresh token of family familyID and
// returns its row and its raw value. The raw value goes to the app and is
// never stored.
func (s *Service) createRefreshToken(ctx context.Context, st *store.Store, userID, familyID, deviceName string, now time.Time) (store.RefreshToken, string, error) {
	raw := newRefreshToken()
	token := store.RefreshToken{
		ID:         uuid.NewString(),
		UserID:     userID,
		FamilyID:   familyID,
		TokenHash:  hashToken(raw),
		DeviceName: cleanDeviceName(deviceName),
		ExpiresAt:  now.Add(RefreshTokenTTL),
		CreatedAt:  now,
	}
	if err := st.CreateRefreshToken(ctx, &token); err != nil {
		return store.RefreshToken{}, "", err
	}
	return token, raw, nil
}

// newRefreshToken returns 32 random bytes encoded as base64url: 43
// characters that are safe in JSON, headers and URLs.
func newRefreshToken() string {
	b := make([]byte, 32)
	rand.Read(b) // crypto/rand.Read never fails since Go 1.24
	return base64.RawURLEncoding.EncodeToString(b)
}

// hashToken returns the SHA-256 of a refresh token, in hex. Unlike a
// password, a refresh token is 256 random bits with nothing to guess, so a
// fast hash is enough: it only has to make a stolen copy of the database
// useless.
func hashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}
