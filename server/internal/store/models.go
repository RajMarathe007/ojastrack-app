package store

import (
	"bytes"
	"strconv"
	"time"
	"unicode/utf8"
)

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

	// Size is what the record counts for, in bytes, against the account's
	// storage limit and a pull's page budget: SizeOf, worked out when the
	// record is written, so that neither check has to read the data.
	// Records written before this column existed have 0 here until
	// Migrate fills it in; sizeSQL estimates theirs until then.
	Size int64 `gorm:"not null;default:0"`
}

// RecordOverheadBytes is what one record costs beyond its table name, id
// and data. In Postgres that is the row's header and its other columns
// (user id, device id, seq, updated_at, deleted, size), plus an entry in
// the primary key's index and one in the seq index: about 170 bytes,
// rounded up here. It is also more than the JSON a pulled or exported
// change adds around its table, id and data ({"table":"","id":"",
// "updated_at":1766455200,"deleted":false,"data":,"seq":12345}: under 100
// bytes).
const RecordOverheadBytes = 200

// SizeOf returns the size to store in Record.Size for a record with this
// table name, id and data, in bytes. It is meant to be at least what the
// record costs, both in the database and in a sync answer or export:
//
//   - The data, as a sync answer sends it. Go's JSON encoder writes the
//     characters U+2028 and U+2029 as six-byte escapes (\u2028), where
//     UTF-8 needs three, because old JavaScript could not have them in a
//     string; the standard library has no setting to turn that off. So
//     each of them counts six bytes.
//   - The table name and the id twice: once in the row, and once more in
//     the primary key's index. The id counts as the encoder writes it too
//     (see jsonTextBytes), since it is a string the app chose.
//   - RecordOverheadBytes for everything else.
//
// Counting only the data would let an account fill the database with rows
// of "{}" that each count two bytes but cost hundreds.
func SizeOf(table, rowID string, data []byte) int64 {
	jsEscapes := bytes.Count(data, []byte("\u2028")) + bytes.Count(data, []byte("\u2029"))
	dataBytes := len(data) + 3*jsEscapes // 3 more for each, 6 instead of 3
	keyBytes := len(table) + jsonTextBytes(rowID)
	return int64(dataBytes + 2*keyBytes + RecordOverheadBytes)
}

// jsonTextBytes returns at most how many bytes s takes inside a JSON
// string as Go's encoder writes it. The data needs no such care: it is
// JSON already, in which control characters, quotes and backslashes are
// escaped by the app, so only U+2028 and U+2029 grow.
func jsonTextBytes(s string) int {
	n := 0
	for _, r := range s {
		switch {
		case r < 0x20:
			n += 6 // a control character, at worst \u001f
		case r == '"' || r == '\\':
			n += 2 // \" and \\
		case r == '\u2028' || r == '\u2029':
			n += 6
		default:
			n += utf8.RuneLen(r) // U+FFFD for bad bytes, which is what goes out
		}
	}
	return n
}

// sizeSQL is the SQL for a record's size: the stored Size, or for a record
// written before Size existed (Size 0; SizeOf is never below
// RecordOverheadBytes) the same sum as SizeOf, made from what SQL can
// measure. Migrate fills those in, so this is for any that an older
// server writes while a new one starts. SQL's length() counts characters, not bytes, in Postgres and
// SQLite alike, so a row of Devanagari or emoji text, three or four bytes
// a character, comes out smaller than it is; it is the best guess left.
var sizeSQL = "CASE WHEN size > 0 THEN size ELSE length(data) + 2 * (length(tbl) + length(row_id)) + " +
	strconv.Itoa(RecordOverheadBytes) + " END"
