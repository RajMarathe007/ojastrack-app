package store

import "time"

// User is an account. Seq is the user's own change counter: every record
// write takes the next number, which gives the user's records a total order
// that devices follow with their cursor.
type User struct {
	ID           string `gorm:"type:uuid;primaryKey"`
	Email        string `gorm:"not null;uniqueIndex"`
	PasswordHash string `gorm:"not null"`
	Seq          int64  `gorm:"not null"`
	LastSyncAt   *time.Time
	CreatedAt    time.Time `gorm:"not null"`
	UpdatedAt    time.Time `gorm:"not null"`

	// These two fields are never loaded. They exist so that AutoMigrate
	// creates foreign keys with ON DELETE CASCADE: deleting a user row then
	// deletes the user's tokens and records in the same statement.
	RefreshTokens []RefreshToken `gorm:"constraint:OnDelete:CASCADE"`
	Records       []Record       `gorm:"constraint:OnDelete:CASCADE"`
}

// RefreshToken is one refresh token of a sign-in. Signing in starts a family;
// every refresh replaces the family's current token with a new one, so the
// family is the chain of tokens one device has held since it signed in.
//
// Only the SHA-256 of the token is stored: a copy of the database alone
// cannot be used to sign in.
type RefreshToken struct {
	ID         string    `gorm:"type:uuid;primaryKey"`
	UserID     string    `gorm:"type:uuid;not null;index"`
	FamilyID   string    `gorm:"type:uuid;not null;index"`
	TokenHash  string    `gorm:"not null;uniqueIndex"`
	DeviceName string    `gorm:"not null"`
	ExpiresAt  time.Time `gorm:"not null"`
	RevokedAt  *time.Time
	ReplacedBy *string   `gorm:"type:uuid"` // the token this one was exchanged for
	CreatedAt  time.Time `gorm:"not null"`
}

// Record is the server's copy of one row of the app's database. The server
// never looks inside Data: it only needs the key, the app's updated_at and
// the deleted flag to decide which version of a row wins.
//
// The primary key (user_id, tbl, row_id) makes each row unique per user.
// The unique index on (user_id, seq) serves the pull query, which reads a
// user's records in seq order, and guarantees no two writes share a number.
type Record struct {
	UserID string `gorm:"type:uuid;primaryKey;uniqueIndex:idx_records_user_seq,priority:1"`
	Table  string `gorm:"column:tbl;primaryKey"` // "table" is a reserved word in SQL
	RowID  string `gorm:"primaryKey"`

	// UpdatedAt is the app's timestamp in Unix seconds, not the server's.
	// GORM fills fields named UpdatedAt with the current time on every save
	// unless told otherwise, which would destroy last-write-wins.
	UpdatedAt int64  `gorm:"not null;autoUpdateTime:false"`
	Deleted   bool   `gorm:"not null"`
	Data      string `gorm:"type:text;not null"` // the row as a JSON object
	Seq       int64  `gorm:"not null;uniqueIndex:idx_records_user_seq,priority:2"`
	DeviceID  string `gorm:"type:uuid;not null"` // the device that wrote this version
}
