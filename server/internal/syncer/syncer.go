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
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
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

// maxPullBytes caps the size of one page of pulled changes, counted with
// store.SizeOf, which is never less than what a change takes in the
// answer. Rows may be up to 1 MB, so a full page of 1000 could be 1 GB:
// more memory than a free server has, and more than a phone wants in one
// download. The answer is built whole in memory before it is sent (the
// rows as read, their JSON, and the encoded answer), so one page costs the
// server a few times this much while it is on its way, and several syncs
// may be. 2 MB is still far more than the app's usual page of 500 rows of
// a few hundred bytes each; when it does cut a page short, the app asks
// for the rest at once. A page always holds at least one row, so a sync
// never gets stuck.
const maxPullBytes = 2 << 20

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
	DeviceID string  `json:"device_id"`
	Cursor   int64   `json:"cursor"` // the last cursor this device received; 0 the first time
	Limit    *int    `json:"limit"`  // how many changes to pull; nil when absent (DefaultLimit), 0 to only push
	Changes  Changes `json:"changes"`
}

// Changes is the list of changes in a request. It decodes itself, one
// element at a time, so that a list longer than MaxChanges is refused at the
// first element too many. Decoded the ordinary way, a 2 MB body holding
// "changes":[{},{},{},...] would first become some 700,000 empty changes,
// well over 200 MB of memory, before anything could count them.
type Changes []Change

// UnmarshalJSON decodes a JSON array of changes, or null for none. It
// returns a *ValidationError with the code too_many_changes as soon as the
// array holds more than MaxChanges elements, without decoding the rest.
func (c *Changes) UnmarshalJSON(data []byte) error {
	// Start from an empty list, keeping any memory it already has: a
	// decoder may call this on a value that held something before.
	*c = (*c)[:0]

	dec := json.NewDecoder(bytes.NewReader(data))
	start, err := dec.Token()
	if err != nil {
		return err
	}
	if start == nil {
		return nil // null: no changes
	}
	if start != json.Delim('[') {
		return &json.UnmarshalTypeError{Value: "non-array", Type: reflect.TypeFor[Changes](), Field: "changes"}
	}
	for dec.More() {
		if len(*c) == MaxChanges {
			return tooManyChanges()
		}
		var ch Change
		if err := dec.Decode(&ch); err != nil {
			return changeDecodeError(err, len(*c))
		}
		*c = append(*c, ch)
	}
	_, err = dec.Token() // the closing ]
	return err
}

// changeDecodeError says which change a decoding error came from, so the
// client reads that changes[3].updated_at has the wrong type, not just
// updated_at. A change that is not an object at all, such as the 0 in
// [0,0,0], gets the same treatment: the first one ends the decoding.
func changeDecodeError(err error, index int) error {
	var typeErr *json.UnmarshalTypeError
	if !errors.As(err, &typeErr) {
		return err
	}
	field := fmt.Sprintf("changes[%d]", index)
	if typeErr.Field != "" {
		field += "." + typeErr.Field
	}
	return &json.UnmarshalTypeError{Value: typeErr.Value, Type: typeErr.Type, Offset: typeErr.Offset, Field: field}
}

// tooManyChanges is the error for a request with more than MaxChanges
// changes.
func tooManyChanges() *ValidationError {
	return invalid("too_many_changes", "Send at most %d changes per request.", MaxChanges)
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

// MaxConcurrentSyncs is how many syncs may run their transaction at once.
// Each one holds a database connection from its start to its commit, even
// while it waits for the user's row lock. Keeping this below
// store.MaxOpenConns leaves connections free for sign-ins, refreshes,
// /v1/me and the export, however many syncs arrive together.
const MaxConcurrentSyncs = store.MaxOpenConns - 4

// slotWait is how long a sync waits for one of the MaxConcurrentSyncs
// slots before it gives up with ErrBusy. A sync usually takes well under a
// second, so a wait this long means the server is swamped.
const slotWait = 5 * time.Second

// ErrBusy means every sync slot stayed taken for slotWait. The client
// should wait a moment and try again.
var ErrBusy = errors.New("syncer: too many syncs at once")

// DefaultMaxAccountBytes is how much one account may keep when the
// configuration does not say: 100 MB, with each record counted by
// store.SizeOf (its data, its table and id, and a fixed amount for the
// rest). One person's tracking data is a few MB at most, so this only
// stops an account that is being misused, before it fills the database.
// It also bounds the account's export, which is never larger than the sum
// of its records' sizes.
const DefaultMaxAccountBytes = 100 << 20

// A QuotaError means a push would take the account past its storage limit.
// Nothing of the request was stored.
type QuotaError struct {
	Limit int64 // the limit in bytes
}

func (e *QuotaError) Error() string {
	return fmt.Sprintf("the account would hold more than its limit of %d bytes", e.Limit)
}

// Config holds what a Syncer needs.
type Config struct {
	// Now returns the current time; it stamps each user's last sync. Nil
	// means time.Now.
	Now func() time.Time
	// MaxAccountBytes caps what one account may keep, in bytes, as
	// store.SizeOf counts each record. Zero means DefaultMaxAccountBytes.
	MaxAccountBytes int64
}

// Syncer runs syncs and exports against a store. It is safe for concurrent
// use.
type Syncer struct {
	store           *store.Store
	now             func() time.Time
	maxAccountBytes int64

	// slots is a counting semaphore of MaxConcurrentSyncs places: a sync
	// sends into it to take a place and receives from it to give the place
	// back.
	slots    chan struct{}
	slotWait time.Duration // slotWait, shorter in tests
}

// New returns a Syncer that keeps records in st.
func New(st *store.Store, cfg Config) *Syncer {
	if cfg.Now == nil {
		cfg.Now = time.Now
	}
	if cfg.MaxAccountBytes == 0 {
		cfg.MaxAccountBytes = DefaultMaxAccountBytes
	}
	return &Syncer{
		store:           st,
		now:             cfg.Now,
		maxAccountBytes: cfg.MaxAccountBytes,
		slots:           make(chan struct{}, MaxConcurrentSyncs),
		slotWait:        slotWait,
	}
}

// MaxAccountBytes returns the most, in bytes as store.SizeOf counts them,
// that one account may keep.
func (s *Syncer) MaxAccountBytes() int64 { return s.maxAccountBytes }

// Sync stores the changes in req for the user and returns what the device
// has not seen yet. Invalid requests return a *ValidationError and change
// nothing, and so does a push that would take the account past its storage
// limit, with a *QuotaError. A user that no longer exists returns
// store.ErrNotFound, and a server with every sync slot taken returns
// ErrBusy.
func (s *Syncer) Sync(ctx context.Context, userID string, req Request) (Result, error) {
	deviceID, limit, err := validate(req)
	if err != nil {
		return Result{}, err
	}

	release, err := s.takeSlot(ctx)
	if err != nil {
		return Result{}, err
	}
	defer release()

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

		pushed, err := push(ctx, tx, userID, deviceID, req.Changes, user.Seq, s.maxAccountBytes)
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

// takeSlot waits until one of the sync slots is free and takes it. It
// returns ErrBusy when none frees within s.slotWait or the request ends
// first. Call release, exactly once, when the transaction is over.
func (s *Syncer) takeSlot(ctx context.Context) (release func(), err error) {
	timer := time.NewTimer(s.slotWait)
	defer timer.Stop()
	// select waits for whichever comes first: a free place in the
	// semaphore, the end of the request, or the end of the wait.
	select {
	case s.slots <- struct{}{}:
		return func() { <-s.slots }, nil
	case <-ctx.Done():
		return nil, ErrBusy
	case <-timer.C:
		return nil, ErrBusy
	}
}

// An export reads the account a page at a time: at most exportPageRows
// records and about exportPageBytes, as store.SizeOf counts them. Each
// page is a query of its own, so the export holds a database connection
// only while it reads a page, never while it waits for a slow phone to
// take the last one, and the
// server never holds more than a page of the account in memory.
const (
	exportPageRows  = 1000
	exportPageBytes = 4 << 20
)

// Export calls each with every record of the user, deleted rows included,
// lowest seq first, for the person's own copy of their data. It stops at
// the first error each returns and returns that error.
//
// The pages are read one after another, not in one transaction, so that no
// connection is held for the whole export. A sync that runs meanwhile may
// rewrite a row the export has already passed; that row then comes a
// second time, newer, further on. No row can be missed: a write always
// takes a seq higher than every other, and the export reads until no
// higher seq is left.
func (s *Syncer) Export(ctx context.Context, userID string, each func(Change) error) error {
	// Check the account first: a deleted account has no records either,
	// and an empty export would look like a success.
	if _, err := s.store.UserByID(ctx, userID); err != nil {
		return fmt.Errorf("export: %w", err)
	}
	after := int64(0)
	for {
		// As in pull: first the sizes, then as many rows as fit. An empty
		// device id means rows from every device.
		sizes, err := s.store.NextRecordSizes(ctx, userID, "", after, exportPageRows)
		if err != nil {
			return fmt.Errorf("export: %w", err)
		}
		if len(sizes) == 0 {
			// Nothing is left, or the account was deleted meanwhile, which
			// takes its records with it. Check again, so that an export cut
			// short that way fails instead of ending as if it were complete.
			if _, err := s.store.UserByID(ctx, userID); err != nil {
				return fmt.Errorf("export: %w", err)
			}
			return nil
		}
		upTo := sizes[fitPage(sizes, exportPageRows, exportPageBytes)-1].Seq
		// Without the user's lock a sync may move some of these rows to a
		// higher seq in between; they then come in a later page. No row
		// can join this range, since new writes take higher seqs, so the
		// page is never larger than measured.
		records, err := s.store.RecordsInRange(ctx, userID, "", after, upTo)
		if err != nil {
			return fmt.Errorf("export: %w", err)
		}
		for _, r := range records {
			if err := each(changeFromRecord(r)); err != nil {
				return err
			}
		}
		after = upTo
	}
}

// fitPage returns how many of sizes, from the first, make a page of at most
// limit rows and budget bytes. A page holds at least one row whenever there
// is one and limit allows it, so a single big row still gets through and a
// sync never gets stuck.
func fitPage(sizes []store.RecordSize, limit int, budget int64) int {
	n, total := 0, int64(0)
	for n < len(sizes) && n < limit {
		if n > 0 && total+sizes[n].Size > budget {
			break
		}
		total += sizes[n].Size
		n++
	}
	return n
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
	// Changes.UnmarshalJSON already stops a body at the first change too
	// many; this covers requests built in Go, as the tests build them.
	if len(req.Changes) > MaxChanges {
		return "", 0, tooManyChanges()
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
// If the writes would take the user's records past maxBytes (as
// store.SizeOf counts them), push writes nothing and returns a
// *QuotaError. Call it inside the transaction that locked the user.
func push(ctx context.Context, tx *store.Store, userID, deviceID string, changes []Change, seq, maxBytes int64) (pushResult, error) {
	res := pushResult{seq: seq}
	if len(changes) == 0 {
		return res, nil
	}

	keys := make([]store.RecordKey, len(changes))
	for i, ch := range changes {
		keys[i] = store.RecordKey{Table: ch.Table, RowID: ch.ID}
	}
	// stored holds the version of each key that is in the database.
	// Nothing else can write this user's records while the user row is
	// locked, so what we read stays true until we commit.
	stored, err := tx.RecordVersions(ctx, userID, keys)
	if err != nil {
		return pushResult{}, err
	}
	// newest holds the newest updated_at known for each key: first what is
	// stored, then what this request has already accepted.
	newest := make(map[store.RecordKey]int64, len(stored))
	for key, v := range stored {
		newest[key] = v.UpdatedAt
	}

	var writes []store.Record
	slot := make(map[store.RecordKey]int) // index in writes of each key's write
	for i, ch := range changes {
		key := keys[i]
		if known, ok := newest[key]; ok && ch.UpdatedAt <= known {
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
			Size:      store.SizeOf(ch.Table, ch.ID, ch.Data), // what the page budget and the storage limit count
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

	if err := checkQuota(ctx, tx, userID, writes, stored, maxBytes); err != nil {
		return pushResult{}, err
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

// checkQuota returns a *QuotaError when writes would take the sum of the
// user's record sizes past maxBytes. stored holds the versions the writes
// replace.
//
// Only a push that makes the account bigger is checked. One that keeps its
// size or shrinks it always passes, so an account that is over the limit
// (after the limit was lowered, say) can still sync its edits.
func checkQuota(ctx context.Context, tx *store.Store, userID string, writes []store.Record, stored map[store.RecordKey]store.RecordVersion, maxBytes int64) error {
	var growth int64
	for _, w := range writes {
		growth += w.Size
		if old, ok := stored[store.RecordKey{Table: w.Table, RowID: w.RowID}]; ok {
			growth -= old.Size
		}
	}
	if growth <= 0 {
		return nil
	}
	used, err := tx.StoredBytes(ctx, userID)
	if err != nil {
		return err
	}
	if used+growth > maxBytes {
		return &QuotaError{Limit: maxBytes}
	}
	return nil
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
	n := fitPage(sizes, limit, maxPullBytes)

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
