// Package store keeps users, refresh tokens and synced records in Postgres or
// SQLite through GORM.
//
// The package holds the queries and nothing else: the rules about when to
// run them live in the auth and syncer packages. Every method takes a
// context, so a request that is cancelled or times out also stops its query.
package store

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"time"

	"github.com/glebarez/sqlite"
	"gorm.io/driver/postgres"
	"gorm.io/gorm"
	"gorm.io/gorm/logger"
)

// Errors returned by Store methods. Callers test for them with errors.Is.
var (
	// ErrNotFound means no row matched.
	ErrNotFound = errors.New("store: not found")
	// ErrDuplicate means a row with the same unique key already exists.
	ErrDuplicate = errors.New("store: duplicate key")
)

// Store runs the server's queries. It is safe for concurrent use. Get one
// from Open; inside Tx, the Store passed to the callback runs its queries in
// the transaction.
type Store struct {
	db *gorm.DB
}

// Open connects to the Postgres database at databaseURL, or to the SQLite
// file at sqlitePath when databaseURL is empty. It does not create tables:
// call Migrate for that.
func Open(databaseURL, sqlitePath string) (*Store, error) {
	// Both drivers satisfy the gorm.Dialector interface, so the rest of the
	// package does not care which one it got.
	var dialector gorm.Dialector
	if databaseURL != "" {
		dialector = postgres.New(postgres.Config{
			DSN: databaseURL,
			// Neon's pooled connection string goes through PgBouncer in
			// transaction mode, where one client connection may use a
			// different server connection for each transaction. pgx caches
			// prepared statements per connection by default, which such a
			// pooler can break; the simple protocol sends every query on its
			// own and works with any pooler.
			PreferSimpleProtocol: true,
		})
	} else {
		dialector = sqlite.Open(sqliteDSN(sqlitePath))
	}

	db, err := gorm.Open(dialector, &gorm.Config{
		// Errors are returned to the caller and logged once with the request
		// they belong to. GORM's own logger would log them a second time,
		// together with the query's values: password hashes and row data.
		Logger: logger.Discard,
		// Turn driver-specific errors such as Postgres's 23505 into
		// gorm.ErrDuplicatedKey, so one check works for both databases.
		TranslateError: true,
		NowFunc:        func() time.Time { return time.Now().UTC() },
	})
	if err != nil {
		return nil, fmt.Errorf("open database: %w", err)
	}

	pool, err := db.DB()
	if err != nil {
		return nil, fmt.Errorf("open database: %w", err)
	}
	if databaseURL != "" {
		pool.SetMaxOpenConns(10)
		pool.SetMaxIdleConns(5)
		// Neon suspends an idle database after five minutes and drops every
		// connection when it does. Closing our idle connections a little
		// earlier means the pool never hands out a dead one.
		pool.SetConnMaxIdleTime(4 * time.Minute)
		pool.SetConnMaxLifetime(30 * time.Minute)
	} else {
		// SQLite allows one writer at a time. With a single connection,
		// transactions simply wait their turn in Go instead of failing with
		// "database is locked". Inside Tx, every query must therefore use the
		// transaction's Store: asking the outer Store for a connection would
		// wait forever for the one the transaction holds.
		pool.SetMaxOpenConns(1)
	}

	return &Store{db: db}, nil
}

// sqliteDSN adds the connection settings every SQLite connection needs.
func sqliteDSN(path string) string {
	params := url.Values{}
	params.Add("_pragma", "foreign_keys(1)")     // SQLite ignores foreign keys unless asked, and ON DELETE CASCADE with them
	params.Add("_pragma", "journal_mode(WAL)")   // readers do not block the writer
	params.Add("_pragma", "synchronous(NORMAL)") // safe with WAL, and far fewer disk flushes
	params.Add("_pragma", "busy_timeout(5000)")  // wait up to 5 s for another process's lock
	return path + "?" + params.Encode()
}

// Migrate creates or updates the tables and indexes to match the models.
func (s *Store) Migrate(ctx context.Context) error {
	if err := s.db.WithContext(ctx).AutoMigrate(&User{}, &RefreshToken{}, &Record{}); err != nil {
		return fmt.Errorf("migrate: %w", err)
	}
	return nil
}

// Close closes the database connections.
func (s *Store) Close() error {
	pool, err := s.db.DB()
	if err != nil {
		return err
	}
	return pool.Close()
}

// Tx runs fn in a transaction. If fn returns an error or panics, the
// transaction is rolled back; otherwise it is committed. fn must run its
// queries through tx, not through s.
func (s *Store) Tx(ctx context.Context, fn func(tx *Store) error) error {
	return s.db.WithContext(ctx).Transaction(func(gtx *gorm.DB) error {
		return fn(&Store{db: gtx})
	})
}

// check turns GORM's errors into this package's and says which operation
// failed, so a log line reads "lock user: connection refused" rather than a
// bare driver message.
func check(op string, err error) error {
	switch {
	case err == nil:
		return nil
	case errors.Is(err, gorm.ErrRecordNotFound):
		return ErrNotFound
	case errors.Is(err, gorm.ErrDuplicatedKey):
		return ErrDuplicate
	default:
		return fmt.Errorf("%s: %w", op, err)
	}
}
