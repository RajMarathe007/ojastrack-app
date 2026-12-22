// Package syncer runs POST /v1/sync and GET /v1/export.
//
// A sync does two things in one transaction. Push: store the changes the
// device sends, keeping for each row the version with the newest updated_at
// (last write wins). Pull: return the changes this device has not seen yet,
// in the order they were written, starting after the device's cursor.
//
// The server never looks inside a row. It stores the app's JSON as it came
// and compares only updated_at, so the app can add tables and columns
// without any change here.
package syncer

import (
	"context"
	"encoding/json"
	"fmt"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
)

// Limits from the API contract.
const (
	MaxChanges   = 500     // changes in one request
	DefaultLimit = 500     // changes pulled when the request has no limit
	MaxLimit     = 1000    // the largest limit a request may ask for
	MaxIDLength  = 128     // characters in a row id
	MaxDataBytes = 1 << 20 // bytes of JSON in one row
)

// The range of updated_at, in Unix seconds. The contract asks for seconds,
// which have 10 digits until the year 2286; milliseconds have 13. A row
// stamped in milliseconds would look newer than every later edit stamped in
// seconds, so each of those edits would be ignored and lost without an
// error. Zero is what a missing updated_at decodes to, so it is refused too.
const (
	MinUpdatedAt = 1
	MaxUpdatedAt = 9_999_999_999
)

// maxPullBytes caps the row data in one response. Rows may be up to 1 MB,
// so a full page of 1000 could be 1 GB: more memory than a free server has,
// and more than a phone wants in one download. A page always holds at least
// one row, so a sync never gets stuck.
const maxPullBytes = 8 << 20

// tablePattern is what a table name must look like: lower-case, starting
// with a letter, at most 64 characters.
var tablePattern = regexp.MustCompile(`^[a-z][a-z0-9_]{0,63}$`)

// Change is one row as the app sends it and gets it back. Deleted rows are
// changes too: the app deletes softly, and Data carries the deletion time.
type Change struct {
	Table     string          `json:"table"`
	ID        string          `json:"id"`
	UpdatedAt int64           `json:"updated_at"` // Unix seconds, set by the app
	Deleted   bool            `json:"deleted"`
	Data      json.RawMessage `json:"data"` // the full row as a JSON object
}

// PulledChange is a Change with its place in the user's sequence. The
// embedded Change's fields appear at the top level of its JSON.
type PulledChange struct {
	Change
	Seq int64 `json:"seq"`
}

// Request is the body of POST /v1/sync.
type Request struct {
	DeviceID string   `json:"device_id"`
	Cursor   int64    `json:"cursor"` // the last cursor this device received; 0 the first time
	Limit    *int     `json:"limit"`  // how many changes to pull; nil when absent (DefaultLimit), 0 to only push
	Changes  []Change `json:"changes"`
}

// Result is the answer to POST /v1/sync.
type Result struct {
	Accepted int            `json:"accepted"` // changes written
	Ignored  int            `json:"ignored"`  // changes not newer than the stored row
	Changes  []PulledChange `json:"changes"`
	Cursor   int64          `json:"cursor"` // send this as the next request's cursor
	More     bool           `json:"more"`   // true when more changes wait: call again without changes
}

// A ValidationError says why a request was refused. Code is the API's error
// code and Message a sentence for whoever reads the app's logs.
type ValidationError struct {
	Code    string
	Message string
}

func (e *ValidationError) Error() string { return e.Message }

// invalid returns a ValidationError with a formatted message.
func invalid(code, format string, args ...any) *ValidationError {
	return &ValidationError{Code: code, Message: fmt.Sprintf(format, args...)}
}

// Syncer runs syncs and exports against a store. It is safe for concurrent
// use.
type Syncer struct {
	store *store.Store
	now   func() time.Time
}

// New returns a Syncer that keeps records in st. now returns the current
// time (time.Now outside tests); it stamps each user's last sync.
func New(st *store.Store, now func() time.Time) *Syncer {
	return &Syncer{store: st, now: now}
}

// Sync stores the changes in req for the user and returns what the device
// has not seen yet. Invalid requests return a *ValidationError and change
// nothing; a user that no longer exists returns store.ErrNotFound.
func (s *Syncer) Sync(ctx context.Context, userID string, req Request) (Result, error) {
	deviceID, limit, err := validate(req)
	if err != nil {
		return Result{}, err
	}

	var res Result
	err = s.store.Tx(ctx, func(tx *store.Store) error {
		// Lock the user's row before anything else. A second sync of the
		// same user, from another device, waits here until this one
		// commits. That keeps seq numbers in commit order: without the
		// lock, a sync holding seq 11 could commit after another holding
		// 12, and a device reading in between would move its cursor past
		// 11 and never see it.
		user, err := tx.LockUser(ctx, userID)
		if err != nil {
			return err
		}

		pushed, err := push(ctx, tx, userID, deviceID, req.Changes, user.Seq)
		if err != nil {
			return err
		}
		pulled, err := pull(ctx, tx, userID, deviceID, req.Cursor, limit, pushed.seq)
		if err != nil {
			return err
		}
		res = Result{
			Accepted: pushed.accepted,
			Ignored:  pushed.ignored,
			Changes:  pulled.changes,
			Cursor:   pulled.cursor,
			More:     pulled.more,
		}
		return tx.SaveSyncState(ctx, userID, pushed.seq, s.now().UTC())
	})
	if err != nil {
		return Result{}, fmt.Errorf("sync: %w", err)
	}
	return res, nil
}

// Export returns every record of the user, deleted rows included, for the
// person's own copy of their data.
func (s *Syncer) Export(ctx context.Context, userID string) ([]Change, error) {
	// Check the account first: a deleted account has no records either,
	// and an empty export would look like a success.
	if _, err := s.store.UserByID(ctx, userID); err != nil {
		return nil, fmt.Errorf("export: %w", err)
	}
	records, err := s.store.AllRecords(ctx, userID)
	if err != nil {
		return nil, fmt.Errorf("export: %w", err)
	}
	changes := make([]Change, 0, len(records))
	for _, r := range records {
		changes = append(changes, changeFromRecord(r))
	}
	return changes, nil
}

// validate checks req against the contract's limits. It returns the device
// id in canonical form and the number of changes to pull.
func validate(req Request) (deviceID string, limit int, err error) {
	id, err := uuid.Parse(req.DeviceID)
	if err != nil {
		return "", 0, invalid("invalid_device_id", "device_id must be a UUID.")
	}
	if req.Cursor < 0 {
		return "", 0, invalid("invalid_cursor", "cursor must be 0 or more.")
	}
	limit = DefaultLimit
	if req.Limit != nil {
		limit = *req.Limit
	}
	if limit < 0 || limit > MaxLimit {
		return "", 0, invalid("invalid_limit", "limit must be from 0 to %d.", MaxLimit)
	}
	if len(req.Changes) > MaxChanges {
		return "", 0, invalid("too_many_changes", "Send at most %d changes per request; this one has %d.", MaxChanges, len(req.Changes))
	}
	for i, ch := range req.Changes {
		if problem := problemWith(ch); problem != "" {
			return "", 0, invalid("invalid_change", "changes[%d]: %s.", i, problem)
		}
	}
	return id.String(), limit, nil
}

// problemWith says what is wrong with a change, or returns "" when nothing
// is.
func problemWith(ch Change) string {
	switch {
	case !tablePattern.MatchString(ch.Table):
		return fmt.Sprintf("table %q must match %s", ch.Table, tablePattern)
	case ch.ID == "" || utf8.RuneCountInString(ch.ID) > MaxIDLength:
		return fmt.Sprintf("id must be 1 to %d characters", MaxIDLength)
	case strings.ContainsRune(ch.ID, 0):
		return "id must not contain NUL characters" // Postgres text cannot hold them
	case ch.UpdatedAt < MinUpdatedAt || ch.UpdatedAt > MaxUpdatedAt:
		return fmt.Sprintf("updated_at must be Unix seconds from %d to %d; it is %d", MinUpdatedAt, MaxUpdatedAt, ch.UpdatedAt)
	case len(ch.Data) == 0 || ch.Data[0] != '{':
		// The JSON decoder has already checked that data is valid JSON and
		// dropped the spaces around it, so the first byte tells its kind.
		return "data must be a JSON object"
	case len(ch.Data) > MaxDataBytes:
		return fmt.Sprintf("data must be at most %d bytes; it is %d", MaxDataBytes, len(ch.Data))
	case !utf8.Valid(ch.Data):
		// Data is kept as the raw bytes that arrived, and Postgres refuses
		// text that is not UTF-8. (Table and id are decoded into Go
		// strings, which replaces bad bytes, so they cannot hit this.)
		return "data must be valid UTF-8"
	}
	return ""
}

// pushResult is what push did.
type pushResult struct {
	accepted int   // changes written
	ignored  int   // changes not newer than the stored row
	seq      int64 // the user's counter after the writes
}

// push writes each change that is newer than the stored row, or whose row
// is new, and ignores the rest. seq is the user's counter before the push.
// Call it inside the transaction that locked the user.
func push(ctx context.Context, tx *store.Store, userID, deviceID string, changes []Change, seq int64) (pushResult, error) {
	res := pushResult{seq: seq}
	if len(changes) == 0 {
		return res, nil
	}

	keys := make([]store.RecordKey, len(changes))
	for i, ch := range changes {
		keys[i] = store.RecordKey{Table: ch.Table, RowID: ch.ID}
	}
	// newest holds the newest updated_at known for each key: first what is
	// stored, then what this request has already accepted. Nothing else can
	// write this user's records while the user row is locked, so what we
	// read stays true until we commit.
	newest, err := tx.RecordVersions(ctx, userID, keys)
	if err != nil {
		return pushResult{}, err
	}

	var writes []store.Record
	slot := make(map[store.RecordKey]int) // index in writes of each key's write
	for i, ch := range changes {
		key := keys[i]
		if stored, ok := newest[key]; ok && ch.UpdatedAt <= stored {
			res.ignored++ // equal or older: the stored version stays
			continue
		}
		newest[key] = ch.UpdatedAt
		res.accepted++

		record := store.Record{
			UserID:    userID,
			Table:     ch.Table,
			RowID:     ch.ID,
			UpdatedAt: ch.UpdatedAt,
			Deleted:   ch.Deleted,
			Data:      string(ch.Data),
			DeviceID:  deviceID,
		}
		if j, ok := slot[key]; ok {
			// The same row changed again later in this request. Only its
			// final version is written, and it keeps the first one's
			// place: one row, one write, one seq number.
			writes[j] = record
			continue
		}
		slot[key] = len(writes)
		writes = append(writes, record)
	}

	for i := range writes {
		res.seq++
		writes[i].Seq = res.seq
	}
	if err := tx.UpsertRecords(ctx, writes); err != nil {
		return pushResult{}, err
	}
	return res, nil
}

// pullResult is one page of changes for a device.
type pullResult struct {
	changes []PulledChange
	cursor  int64 // the cursor the device sends next time
	more    bool  // whether more changes wait after this page
}

// pull returns, lowest seq first, up to limit changes after cursor that
// deviceID did not write itself. lastSeq is the user's highest seq.
func pull(ctx context.Context, tx *store.Store, userID, deviceID string, cursor int64, limit int, lastSeq int64) (pullResult, error) {
	// A cursor past the newest seq cannot have come from the database as it
	// is now: it was restored from a backup, or the app kept the cursor of
	// a deleted account. The next writes will take the numbers after
	// lastSeq, so pulling from there gets them to the device; keeping the
	// cursor would skip them, silently, until the sequence caught up.
	cursor = min(cursor, lastSeq)

	// First read only the size of the next rows, one more than the limit to
	// learn whether more remain, and choose as many as fit in maxPullBytes.
	sizes, err := tx.NextRecordSizes(ctx, userID, deviceID, cursor, limit+1)
	if err != nil {
		return pullResult{}, err
	}
	n, total := 0, int64(0)
	for n < len(sizes) && n < limit {
		if n > 0 && total+sizes[n].Size > maxPullBytes {
			break
		}
		total += sizes[n].Size
		n++
	}

	res := pullResult{
		changes: []PulledChange{}, // an empty list, not null, in the JSON
		cursor:  cursor,           // nothing looked at: the cursor stays
		more:    n < len(sizes),
	}
	if n > 0 {
		// Then load the chosen rows. The user row is still locked, so they
		// are exactly the rows measured above.
		records, err := tx.RecordsInRange(ctx, userID, deviceID, cursor, sizes[n-1].Seq)
		if err != nil {
			return pullResult{}, err
		}
		for _, r := range records {
			res.changes = append(res.changes, PulledChange{Change: changeFromRecord(r), Seq: r.Seq})
		}
	}

	switch {
	case n > 0 && res.more:
		// The page is full: continue after its last row next time.
		res.cursor = sizes[n-1].Seq
	case limit > 0 && !res.more:
		// Every record after the cursor was looked at, including those
		// this device wrote itself and does not need back, so the cursor
		// moves to the newest.
		res.cursor = lastSeq
	}
	return res, nil
}

// changeFromRecord turns a stored record back into the change the app sent.
func changeFromRecord(r store.Record) Change {
	return Change{
		Table:     r.Table,
		ID:        r.RowID,
		UpdatedAt: r.UpdatedAt,
		Deleted:   r.Deleted,
		Data:      json.RawMessage(r.Data),
	}
}
