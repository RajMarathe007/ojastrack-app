package store

import (
	"context"
	"time"

	"gorm.io/gorm/clause"
)

// CreateUser inserts u. It returns ErrDuplicate when the email is taken.
func (s *Store) CreateUser(ctx context.Context, u *User) error {
	return check("create user", s.db.WithContext(ctx).Create(u).Error)
}

// UserByID returns the user with this id, or ErrNotFound.
func (s *Store) UserByID(ctx context.Context, id string) (User, error) {
	var u User
	err := s.db.WithContext(ctx).Where("id = ?", id).Take(&u).Error
	return u, check("find user", err)
}

// UserByEmail returns the user with this email, or ErrNotFound.
func (s *Store) UserByEmail(ctx context.Context, email string) (User, error) {
	var u User
	err := s.db.WithContext(ctx).Where("email = ?", email).Take(&u).Error
	return u, check("find user by email", err)
}

// LockUser reads the user and locks the row until the transaction ends, so
// that two syncs of the same user run one after the other. Call it inside Tx.
//
// On Postgres this is SELECT ... FOR UPDATE: a second transaction asking for
// the same lock waits until the first commits, then reads the updated row.
// SQLite has no row locks and GORM leaves the clause out, but the store runs
// SQLite transactions one at a time, which gives the same guarantee.
func (s *Store) LockUser(ctx context.Context, id string) (User, error) {
	var u User
	err := s.db.WithContext(ctx).
		Clauses(clause.Locking{Strength: clause.LockingStrengthUpdate}).
		Where("id = ?", id).
		Take(&u).Error
	return u, check("lock user", err)
}

// SaveSyncState stores the user's change counter and the time of their
// latest sync.
func (s *Store) SaveSyncState(ctx context.Context, id string, seq int64, at time.Time) error {
	err := s.db.WithContext(ctx).
		Model(&User{}).
		Where("id = ?", id).
		Updates(map[string]any{"seq": seq, "last_sync_at": at}).Error
	return check("save sync state", err)
}

// DeleteUser deletes the user. The foreign keys' ON DELETE CASCADE deletes
// the user's refresh tokens and records in the same statement. It returns
// ErrNotFound when there is no such user.
func (s *Store) DeleteUser(ctx context.Context, id string) error {
	res := s.db.WithContext(ctx).Where("id = ?", id).Delete(&User{})
	if res.Error != nil {
		return check("delete user", res.Error)
	}
	if res.RowsAffected == 0 {
		return ErrNotFound
	}
	return nil
}
