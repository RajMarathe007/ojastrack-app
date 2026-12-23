// Package auth creates accounts, signs people in and keeps them signed in.
//
// A sign-in hands the app two tokens. The access token is a short-lived JWT
// that the server checks without touching the database. The refresh token is
// a long-lived random string, stored only as a hash, that the app exchanges
// for a new pair when the access token expires. Every exchange retires the
// old refresh token; if a retired one ever comes back, it has been copied,
// and the whole sign-in is ended.
//
// The package knows nothing about HTTP: it takes plain values and returns
// plain values and errors, and the httpapi package turns them into responses.
package auth

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"golang.org/x/crypto/bcrypt"

	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
)

// Token lifetimes from the API contract.
const (
	AccessTokenTTL  = 15 * time.Minute
	RefreshTokenTTL = 60 * 24 * time.Hour
)

// Errors returned by Service. The HTTP layer maps each one to a status code
// and an error code, so callers compare with errors.Is.
var (
	ErrInvalidEmail       = errors.New("invalid email")
	ErrWeakPassword       = errors.New("password must be 8 to 72 bytes")
	ErrEmailTaken         = errors.New("email taken")
	ErrInvalidCredentials = errors.New("invalid email or password")
	ErrInvalidToken       = errors.New("refresh token unknown, expired or revoked")
	ErrTokenReused        = errors.New("refresh token reused")
	ErrInvalidAccessToken = errors.New("invalid access token")
	// ErrBusy means every password hashing slot stayed taken while the
	// request waited; the client should try again in a few seconds.
	ErrBusy = errors.New("too many password checks at once")
)

// MaxConcurrentHashes is how many bcrypt hashes or checks run at once,
// for everyone together. Each one keeps a CPU busy for its whole run, about
// 2.5 seconds on a free instance's tenth of a core, and bcrypt cannot be
// stopped once it has started, whatever the request's deadline says. The
// rate limit is per IP address, so callers with many addresses could
// otherwise start enough hashes to stall the whole server, syncs included.
const MaxConcurrentHashes = 2

// hashWait is how long a sign-in waits for a hashing slot before it gives
// up with ErrBusy: enough for a few sign-ins ahead of it, short of the
// app's own timeout.
const hashWait = 10 * time.Second

// User is the part of an account the app sees.
type User struct {
	ID        string `json:"id"`
	Email     string `json:"email"`
	CreatedAt int64  `json:"created_at"` // Unix seconds
}

// Session is the answer to register, login and refresh. The JSON field names
// are the API's.
type Session struct {
	User         User   `json:"user"`
	AccessToken  string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
	ExpiresIn    int64  `json:"expires_in"` // seconds until AccessToken expires
}

// Config holds what a Service needs.
type Config struct {
	// Secret signs and checks access tokens. It must be at least 32 bytes.
	Secret []byte
	// BcryptCost is the work factor for password hashes. Zero means
	// DefaultBcryptCost; tests pass bcrypt.MinCost to run fast.
	BcryptCost int
	// Now returns the current time. Nil means time.Now; tests pass a clock
	// they can move forward to expire tokens.
	Now func() time.Time
}

// Service signs people up and in and manages their tokens. It is safe for
// concurrent use.
type Service struct {
	store      *store.Store
	secret     []byte
	bcryptCost int
	now        func() time.Time

	// dummyHash is checked against the password when a login names an email
	// with no account, so that answer takes as long as a wrong password and
	// response times do not reveal which emails have accounts.
	dummyHash []byte

	// hashSlots is a counting semaphore of MaxConcurrentHashes places
	// around every bcrypt call; see hashing.
	hashSlots chan struct{}
	hashWait  time.Duration // hashWait, shorter in tests
}

// NewService returns a Service that keeps its data in st.
func NewService(st *store.Store, cfg Config) (*Service, error) {
	if len(cfg.Secret) < 32 {
		return nil, errors.New("auth: secret must be at least 32 bytes")
	}
	if cfg.BcryptCost == 0 {
		cfg.BcryptCost = DefaultBcryptCost
	}
	if cfg.Now == nil {
		cfg.Now = time.Now
	}
	dummyHash, err := bcrypt.GenerateFromPassword([]byte("not anyone's password"), cfg.BcryptCost)
	if err != nil {
		return nil, fmt.Errorf("auth: %w", err)
	}
	return &Service{
		store:      st,
		secret:     cfg.Secret,
		bcryptCost: cfg.BcryptCost,
		now:        cfg.Now,
		dummyHash:  dummyHash,
		hashSlots:  make(chan struct{}, MaxConcurrentHashes),
		hashWait:   hashWait,
	}, nil
}

// Register creates an account and signs it in on the device that created it.
func (s *Service) Register(ctx context.Context, email, password, deviceName string) (Session, error) {
	email, err := validEmail(email)
	if err != nil {
		return Session{}, err
	}
	hash, err := s.hash(ctx, password)
	if err != nil {
		return Session{}, err
	}

	now := s.now().UTC()
	user := store.User{ID: uuid.NewString(), Email: email, PasswordHash: hash, CreatedAt: now, UpdatedAt: now}
	var session Session
	// The account and its first token are created together: either both
	// exist afterwards or neither does.
	err = s.store.Tx(ctx, func(tx *store.Store) error {
		err := tx.CreateUser(ctx, &user)
		if errors.Is(err, store.ErrDuplicate) {
			return ErrEmailTaken
		}
		if err != nil {
			return err
		}
		session, err = s.startSession(ctx, tx, user, deviceName, now)
		return err
	})
	if err != nil {
		return Session{}, fmt.Errorf("register: %w", err)
	}
	return session, nil
}

// Login signs in to an existing account.
func (s *Service) Login(ctx context.Context, email, password, deviceName string) (Session, error) {
	email, err := validEmail(email)
	if err != nil {
		// Register accepts only valid addresses, so no account has this
		// one: answer as for an unknown email. Checking first also keeps
		// bytes such as NUL, which Postgres refuses in a query, out of the
		// lookup, where they would cause a 500 instead of a 401.
		if _, err := s.matches(ctx, s.dummyHash, password); err != nil {
			return Session{}, err
		}
		return Session{}, ErrInvalidCredentials
	}
	user, err := s.store.UserByEmail(ctx, email)
	if errors.Is(err, store.ErrNotFound) {
		// Do the same bcrypt work as for a real account; see dummyHash.
		if _, err := s.matches(ctx, s.dummyHash, password); err != nil {
			return Session{}, err
		}
		return Session{}, ErrInvalidCredentials
	}
	if err != nil {
		return Session{}, fmt.Errorf("login: %w", err)
	}
	ok, err := s.matches(ctx, []byte(user.PasswordHash), password)
	if err != nil {
		return Session{}, err
	}
	if !ok {
		return Session{}, ErrInvalidCredentials
	}

	session, err := s.startSession(ctx, s.store, user, deviceName, s.now().UTC())
	if err != nil {
		return Session{}, fmt.Errorf("login: %w", err)
	}
	return session, nil
}

// Refresh exchanges a refresh token for a new access token and a new refresh
// token. The old refresh token stops working.
//
// Presenting a token that was already exchanged means two parties hold the
// same token: the app and a thief, or two copies of the app. The server
// cannot tell which one is honest, so it ends the sign-in for both by
// revoking every token of the family, and returns ErrTokenReused.
func (s *Service) Refresh(ctx context.Context, refreshToken string) (Session, error) {
	now := s.now().UTC()
	var (
		session Session
		reused  bool
	)
	err := s.store.Tx(ctx, func(tx *store.Store) error {
		// Lock the token's row so that two requests with the same token
		// are handled one after the other: the second sees the first's
		// exchange and is treated as reuse.
		old, err := tx.LockRefreshTokenByHash(ctx, hashToken(refreshToken))
		if errors.Is(err, store.ErrNotFound) {
			return ErrInvalidToken
		}
		if err != nil {
			return err
		}

		switch {
		case old.ReplacedBy != nil:
			// Returning an error here would roll the revocation back, so
			// commit it and report the reuse after the transaction.
			reused = true
			return tx.RevokeTokenFamily(ctx, old.FamilyID, now)
		case old.RevokedAt != nil, !now.Before(old.ExpiresAt):
			return ErrInvalidToken
		}

		user, err := tx.UserByID(ctx, old.UserID)
		if err != nil {
			return err
		}
		next, raw, err := s.createRefreshToken(ctx, tx, user.ID, old.FamilyID, old.DeviceName, now)
		if err != nil {
			return err
		}
		if err := tx.MarkRefreshTokenReplaced(ctx, old.ID, next.ID, now); err != nil {
			return err
		}
		session, err = s.newSession(user, raw, now)
		return err
	})
	if err != nil {
		return Session{}, fmt.Errorf("refresh: %w", err)
	}
	if reused {
		return Session{}, ErrTokenReused
	}
	return session, nil
}

// Logout ends the sign-in that refreshToken belongs to by revoking every
// token of its family. An unknown token is not an error: logging out twice,
// or after the account was deleted, simply does nothing the second time.
//
// Access tokens already issued keep working until they expire, at most
// AccessTokenTTL later: checking them never touches the database.
func (s *Service) Logout(ctx context.Context, refreshToken string) error {
	token, err := s.store.RefreshTokenByHash(ctx, hashToken(refreshToken))
	if errors.Is(err, store.ErrNotFound) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("logout: %w", err)
	}
	if err := s.store.RevokeTokenFamily(ctx, token.FamilyID, s.now().UTC()); err != nil {
		return fmt.Errorf("logout: %w", err)
	}
	return nil
}

// startSession signs user in on a device: it starts a new token family with
// its first refresh token and returns the session that carries it.
func (s *Service) startSession(ctx context.Context, st *store.Store, user store.User, deviceName string, now time.Time) (Session, error) {
	familyID := uuid.NewString()
	_, raw, err := s.createRefreshToken(ctx, st, user.ID, familyID, deviceName, now)
	if err != nil {
		return Session{}, err
	}
	return s.newSession(user, raw, now)
}

// newSession signs an access token for user and packs it with the refresh
// token the app should keep.
func (s *Service) newSession(user store.User, refreshToken string, now time.Time) (Session, error) {
	access, err := s.signAccessToken(user.ID, now)
	if err != nil {
		return Session{}, err
	}
	return Session{
		User:         User{ID: user.ID, Email: user.Email, CreatedAt: user.CreatedAt.Unix()},
		AccessToken:  access,
		RefreshToken: refreshToken,
		ExpiresIn:    int64(AccessTokenTTL / time.Second),
	}, nil
}

// hashing waits for one of the MaxConcurrentHashes slots and takes it. It
// returns ErrBusy when none frees within s.hashWait or the request ends
// first. Call release, exactly once, when the bcrypt call is done.
func (s *Service) hashing(ctx context.Context) (release func(), err error) {
	timer := time.NewTimer(s.hashWait)
	defer timer.Stop()
	select {
	case s.hashSlots <- struct{}{}:
		return func() { <-s.hashSlots }, nil
	case <-ctx.Done():
		return nil, ErrBusy
	case <-timer.C:
		return nil, ErrBusy
	}
}

// hash checks the password's length and returns its bcrypt hash, made in
// one of the hashing slots.
func (s *Service) hash(ctx context.Context, password string) (string, error) {
	// A password that will be refused needs no slot.
	if err := validPassword(password); err != nil {
		return "", err
	}
	release, err := s.hashing(ctx)
	if err != nil {
		return "", err
	}
	defer release()
	return hashPassword(password, s.bcryptCost)
}

// matches reports whether password matches the bcrypt hash, checked in one
// of the hashing slots.
func (s *Service) matches(ctx context.Context, hash []byte, password string) (bool, error) {
	release, err := s.hashing(ctx)
	if err != nil {
		return false, err
	}
	defer release()
	return passwordMatches(hash, password), nil
}
