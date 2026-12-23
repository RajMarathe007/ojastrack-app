package auth

import (
	"fmt"
	"net/mail"
	"strings"
	"unicode"

	"golang.org/x/crypto/bcrypt"
)

// Password and email rules from the API contract.
const (
	MinPasswordBytes = 8
	// MaxPasswordBytes is bcrypt's limit: it ignores everything after the
	// 72nd byte. Refusing longer passwords is better than silently
	// shortening them.
	MaxPasswordBytes = 72

	// DefaultBcryptCost makes one hash take about a quarter of a second of
	// a full CPU core: slow for anyone trying millions of guesses against a
	// stolen hash, and still only a moment at sign-in. On a free instance
	// with a tenth of a core it takes about 2.5 seconds, which is why the
	// Service lets only MaxConcurrentHashes run at once. A lower cost would
	// make sign-in quicker there, but it would also make every stolen hash
	// cheaper to crack, for good, while the slowness only costs a few
	// seconds at sign-in, which happens once per phone.
	DefaultBcryptCost = 12

	maxEmailBytes      = 254 // the longest address SMTP can deliver to
	maxDeviceNameRunes = 100
)

// normalizeEmail trims and lower-cases an email, so " Raj@Example.com" and
// "raj@example.com" name the same account.
func normalizeEmail(email string) string {
	return strings.ToLower(strings.TrimSpace(email))
}

// validEmail normalizes email and checks that it is a plain address such as
// a@b.co, with no display name or angle brackets.
func validEmail(email string) (string, error) {
	email = normalizeEmail(email)
	if len(email) > maxEmailBytes {
		return "", ErrInvalidEmail
	}
	addr, err := mail.ParseAddress(email)
	if err != nil || addr.Address != email {
		return "", ErrInvalidEmail
	}
	return email, nil
}

// validPassword returns ErrWeakPassword when the password is too short or
// too long.
func validPassword(password string) error {
	if len(password) < MinPasswordBytes || len(password) > MaxPasswordBytes {
		return ErrWeakPassword
	}
	return nil
}

// hashPassword checks the password's length and returns its bcrypt hash.
func hashPassword(password string, cost int) (string, error) {
	if err := validPassword(password); err != nil {
		return "", err
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(password), cost)
	if err != nil {
		return "", fmt.Errorf("hash password: %w", err)
	}
	return string(hash), nil
}

// passwordMatches reports whether password matches the bcrypt hash.
func passwordMatches(hash []byte, password string) bool {
	// bcrypt compares only the first 72 bytes, so without this check a
	// longer password that starts with the real one would be accepted.
	if len(password) > MaxPasswordBytes {
		return false
	}
	return bcrypt.CompareHashAndPassword(hash, []byte(password)) == nil
}

// cleanDeviceName makes the device name the app sends safe to store: control
// characters are dropped (Postgres cannot store a NUL byte), surrounding
// spaces trimmed, and the length capped.
func cleanDeviceName(name string) string {
	name = strings.Map(func(r rune) rune {
		if unicode.IsControl(r) {
			return -1
		}
		return r
	}, name)
	name = strings.TrimSpace(name)
	if runes := []rune(name); len(runes) > maxDeviceNameRunes {
		name = strings.TrimSpace(string(runes[:maxDeviceNameRunes]))
	}
	return name
}
