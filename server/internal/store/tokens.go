package store

import (
	"context"
	"time"

	"gorm.io/gorm/clause"
)

// CreateRefreshToken inserts t.
func (s *Store) CreateRefreshToken(ctx context.Context, t *RefreshToken) error {
	return check("create refresh token", s.db.WithContext(ctx).Create(t).Error)
}

// RefreshTokenByHash returns the refresh token with this hash, or
// ErrNotFound.
func (s *Store) RefreshTokenByHash(ctx context.Context, hash string) (RefreshToken, error) {
	var t RefreshToken
	err := s.db.WithContext(ctx).Where("token_hash = ?", hash).Take(&t).Error
	return t, check("find refresh token", err)
}

// LockRefreshTokenByHash is RefreshTokenByHash that also locks the row until
// the transaction ends (SELECT ... FOR UPDATE on Postgres), so two requests
// presenting the same token are handled one after the other and cannot both
// exchange it. Call it inside Tx.
func (s *Store) LockRefreshTokenByHash(ctx context.Context, hash string) (RefreshToken, error) {
	var t RefreshToken
	err := s.db.WithContext(ctx).
		Clauses(clause.Locking{Strength: clause.LockingStrengthUpdate}).
		Where("token_hash = ?", hash).
		Take(&t).Error
	return t, check("lock refresh token", err)
}

// MarkRefreshTokenReplaced revokes the token with this id and records which
// token replaced it. A token marked this way that shows up again is a sign
// that it was copied.
func (s *Store) MarkRefreshTokenReplaced(ctx context.Context, id, replacedBy string, at time.Time) error {
	err := s.db.WithContext(ctx).
		Model(&RefreshToken{}).
		Where("id = ?", id).
		Updates(map[string]any{"revoked_at": at, "replaced_by": replacedBy}).Error
	return check("mark refresh token replaced", err)
}

// RevokeTokenFamily revokes every token of a sign-in that is still valid.
func (s *Store) RevokeTokenFamily(ctx context.Context, familyID string, at time.Time) error {
	err := s.db.WithContext(ctx).
		Model(&RefreshToken{}).
		Where("family_id = ? AND revoked_at IS NULL", familyID).
		Update("revoked_at", at).Error
	return check("revoke token family", err)
}
