package store

import (
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"reflect"
	"testing"
	"time"
	"unicode/utf8"
)

const (
	userID   = "6f1c2a52-8f0e-4a4b-9d59-6a0f4d7d2b11"
	deviceID = "0b9a7a63-2c51-4b0e-8e43-5d7f6e9c1a22"
)

// openTestStore opens a migrated SQLite store in a fresh temporary folder.
func openTestStore(t *testing.T, path string) *Store {
	t.Helper()
	st, err := Open("", path)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	// Close before the temporary folder is removed: Windows cannot delete
	// a file that is still open. Cleanups run last-registered first.
	t.Cleanup(func() { st.Close() })
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("Migrate: %v", err)
	}
	return st
}

// seed creates a user with one refresh token and one record.
func seed(t *testing.T, st *Store) {
	t.Helper()
	ctx := context.Background()
	now := time.Now().UTC()
	if err := st.CreateUser(ctx, &User{ID: userID, Email: "a@b.co", PasswordHash: "x", CreatedAt: now, UpdatedAt: now}); err != nil {
		t.Fatalf("CreateUser: %v", err)
	}
	token := RefreshToken{
		ID: "3d0c3a5e-1b8f-4a07-9f4e-2a6c1d9b7e33", UserID: userID, FamilyID: "8e2f4b61-7c3d-4e5a-b9f0-1d2c3b4a5e44",
		TokenHash: "hash", ExpiresAt: now.Add(time.Hour), CreatedAt: now,
	}
	if err := st.CreateRefreshToken(ctx, &token); err != nil {
		t.Fatalf("CreateRefreshToken: %v", err)
	}
	record := Record{UserID: userID, Table: "water_logs", RowID: "w1", UpdatedAt: 100, Data: `{"ml":250}`, Seq: 1, DeviceID: deviceID}
	if err := st.UpsertRecords(ctx, []Record{record}); err != nil {
		t.Fatalf("UpsertRecords: %v", err)
	}
}

// Running the migration on a database that already has data must change
// nothing. On SQLite, GORM rebuilds a table to alter a column, and dropping
// the old users table would cascade to every token and record, so a
// migration that wrongly thinks a column changed would wipe the data.
func TestMigrateTwiceKeepsData(t *testing.T) {
	path := filepath.Join(t.TempDir(), "test.db")
	st := openTestStore(t, path)
	seed(t, st)
	st.Close()

	st = openTestStore(t, path)
	n, err := st.CountRecords(context.Background(), userID)
	if err != nil {
		t.Fatalf("CountRecords: %v", err)
	}
	if n != 1 {
		t.Fatalf("records after second migration = %d, want 1", n)
	}
	if _, err := st.RefreshTokenByHash(context.Background(), "hash"); err != nil {
		t.Fatalf("refresh token after second migration: %v", err)
	}
}

func TestDeleteUserCascades(t *testing.T) {
	st := openTestStore(t, filepath.Join(t.TempDir(), "test.db"))
	seed(t, st)
	ctx := context.Background()

	if err := st.DeleteUser(ctx, userID); err != nil {
		t.Fatalf("DeleteUser: %v", err)
	}
	if n, err := st.CountRecords(ctx, userID); err != nil || n != 0 {
		t.Errorf("records after delete = %d, %v; want 0", n, err)
	}
	if _, err := st.RefreshTokenByHash(ctx, "hash"); !errors.Is(err, ErrNotFound) {
		t.Errorf("refresh token after delete: err = %v, want ErrNotFound", err)
	}
	if err := st.DeleteUser(ctx, userID); !errors.Is(err, ErrNotFound) {
		t.Errorf("second DeleteUser: err = %v, want ErrNotFound", err)
	}
}

func TestCreateUserDuplicateEmail(t *testing.T) {
	st := openTestStore(t, filepath.Join(t.TempDir(), "test.db"))
	seed(t, st)
	now := time.Now().UTC()
	err := st.CreateUser(context.Background(), &User{
		ID: "9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c55", Email: "a@b.co", PasswordHash: "x", CreatedAt: now, UpdatedAt: now,
	})
	if !errors.Is(err, ErrDuplicate) {
		t.Fatalf("CreateUser with a taken email: err = %v, want ErrDuplicate", err)
	}
}

// RecordVersions finds the stored versions of keys from many tables at
// once, and leaves out keys that have no record.
func TestRecordVersions(t *testing.T) {
	st := openTestStore(t, filepath.Join(t.TempDir(), "test.db"))
	seed(t, st) // water_logs/w1 at 100
	ctx := context.Background()
	more := []Record{
		{UserID: userID, Table: "meals", RowID: "m1", UpdatedAt: 200, Data: `{}`, Size: 2, Seq: 2, DeviceID: deviceID},
		{UserID: userID, Table: "notes", RowID: "w1", UpdatedAt: 300, Data: `{}`, Size: 2, Seq: 3, DeviceID: deviceID},
	}
	if err := st.UpsertRecords(ctx, more); err != nil {
		t.Fatalf("UpsertRecords: %v", err)
	}

	keys := []RecordKey{
		{Table: "water_logs", RowID: "w1"},
		{Table: "meals", RowID: "m1"},
		{Table: "notes", RowID: "w1"},
		{Table: "meals", RowID: "w1"},       // an id stored only under another table
		{Table: "habits", RowID: "missing"}, // nothing stored
	}
	got, err := st.RecordVersions(ctx, userID, keys)
	if err != nil {
		t.Fatalf("RecordVersions: %v", err)
	}
	want := map[RecordKey]RecordVersion{
		keys[0]: {UpdatedAt: 100, Size: oldSize(`{"ml":250}`, "water_logs", "w1")}, // seeded without a size: estimated by sizeSQL
		keys[1]: {UpdatedAt: 200, Size: 2},
		keys[2]: {UpdatedAt: 300, Size: 2},
	}
	if len(got) != len(want) {
		t.Fatalf("RecordVersions = %v, want %v", got, want)
	}
	for k, v := range want {
		if got[k] != v {
			t.Errorf("version of %v = %+v, want %+v", k, got[k], v)
		}
	}
	if got, err := st.RecordVersions(ctx, userID, nil); err != nil || len(got) != 0 {
		t.Errorf("RecordVersions of no keys = %v, %v", got, err)
	}
}

// A database from before the size column gets it on the next start, and
// each old record's size is filled in then, in bytes, with nothing else
// about the record changed.
func TestMigrateAddsSizeToOldRecords(t *testing.T) {
	const otherUserID = "c4d5e6f7-0a1b-4c2d-8e3f-4a5b6c7d8e99"
	path := filepath.Join(t.TempDir(), "test.db")
	st := openTestStore(t, path)
	seed(t, st) // water_logs/w1 at seq 1
	ctx := context.Background()
	now := time.Now().UTC()
	if err := st.CreateUser(ctx, &User{ID: otherUserID, Email: "c@d.co", PasswordHash: "x", CreatedAt: now, UpdatedAt: now}); err != nil {
		t.Fatalf("CreateUser: %v", err)
	}
	// Make the database look like one from before the column: drop it and
	// add records the way the old code wrote them. The first account gets
	// exactly two batches' worth, the other a few.
	if err := st.db.Exec("ALTER TABLE records DROP COLUMN size").Error; err != nil {
		t.Fatalf("dropping the size column: %v", err)
	}
	old := `{"text":"नमस्ते"}` // 17 characters (नमस्ते is six), 29 bytes
	insert := func(owner string, n int) {
		for i := 0; i < n; i++ {
			err := st.db.Exec("INSERT INTO records (user_id, tbl, row_id, updated_at, deleted, data, seq, device_id) VALUES (?, 'notes', ?, 100, false, ?, ?, ?)",
				owner, fmt.Sprintf("n%d", i+1), old, i+2, deviceID).Error
			if err != nil {
				t.Fatalf("inserting an old record: %v", err)
			}
		}
	}
	insert(userID, 2*fillSizesBatch-1)
	insert(otherUserID, 3)

	type row struct {
		UserID, Tbl, RowID, Data, DeviceID string
		UpdatedAt, Seq                     int64
		Deleted                            bool
	}
	rows := func() []row {
		var got []row
		err := st.db.Raw("SELECT user_id, tbl, row_id, data, device_id, updated_at, seq, deleted FROM records ORDER BY user_id, seq").Scan(&got).Error
		if err != nil {
			t.Fatalf("reading the records: %v", err)
		}
		return got
	}
	before := rows()
	if len(before) != 2*fillSizesBatch+3 {
		t.Fatalf("%d records before the migration, want %d", len(before), 2*fillSizesBatch+3)
	}
	st.Close()

	st = openTestStore(t, path) // migrates again, adding the column and filling it in
	if after := rows(); !reflect.DeepEqual(after, before) {
		t.Fatalf("the migration changed the records:\n%v\nwant\n%v", after, before)
	}
	type stored struct {
		Tbl, RowID, Data string
		Size             int64
	}
	var sized []stored
	if err := st.db.Raw("SELECT tbl, row_id, data, size FROM records").Scan(&sized).Error; err != nil {
		t.Fatalf("reading the sizes: %v", err)
	}
	for _, r := range sized {
		if want := SizeOf(r.Tbl, r.RowID, []byte(r.Data)); r.Size != want {
			t.Errorf("%s/%s has size %d, want %d", r.Tbl, r.RowID, r.Size, want)
		}
	}
	// The note is counted in bytes, which the estimate from its characters
	// would not do.
	sizes, err := st.NextRecordSizes(ctx, userID, "00000000-0000-4000-8000-000000000000", 0, 2)
	if err != nil {
		t.Fatalf("NextRecordSizes: %v", err)
	}
	want := []RecordSize{{Seq: 1, Size: SizeOf("water_logs", "w1", []byte(`{"ml":250}`))}, {Seq: 2, Size: SizeOf("notes", "n1", []byte(old))}}
	if len(sizes) != 2 || sizes[0] != want[0] || sizes[1] != want[1] || want[1].Size == oldSize(old, "notes", "n1") {
		t.Fatalf("sizes = %v, want %v", sizes, want)
	}

	// A record rewritten now stores its new size, at the next free seq.
	edited := `{"text":"नमस्ते, नमस्ते"}`
	newSize := SizeOf("notes", "n1", []byte(edited))
	next := int64(2*fillSizesBatch + 1)
	if err := st.UpsertRecords(ctx, []Record{{UserID: userID, Table: "notes", RowID: "n1", UpdatedAt: 200, Data: edited, Size: newSize, Seq: next, DeviceID: deviceID}}); err != nil {
		t.Fatalf("UpsertRecords: %v", err)
	}
	sizes, err = st.NextRecordSizes(ctx, userID, "00000000-0000-4000-8000-000000000000", next-1, 10)
	if err != nil || len(sizes) != 1 || sizes[0] != (RecordSize{Seq: next, Size: newSize}) || newSize == want[1].Size {
		t.Fatalf("size after a new write = %v, %v; want %d at seq %d", sizes, err, newSize, next)
	}
}

// oldSize is what sizeSQL estimates for a record written before the size
// column: characters, not bytes, in the same sum as SizeOf.
func oldSize(data, table, rowID string) int64 {
	return int64(utf8.RuneCountInString(data) + 2*(len(table)+len(rowID)) + RecordOverheadBytes)
}

// SizeOf counts a record at least at what it costs: its data as the JSON
// encoder sends it, its table and id twice (the row and the primary key's
// index), and a fixed overhead for the rest.
func TestSizeOf(t *testing.T) {
	tests := []struct {
		name         string
		table, rowID string
		data         string
		want         int
	}{
		{"an empty row still costs its key and the overhead", "notes", "n1", `{}`, 2 + 2*7 + RecordOverheadBytes},
		{"bytes, not characters", "notes", "n1", `{"t":"नमस्ते"}`, 26 + 2*7 + RecordOverheadBytes}, // 6 characters, 18 bytes
		// Each U+2028 or U+2029 goes out as \u2028: six bytes, not three.
		{"line and paragraph separators", "notes", "n1", "{\"t\":\"\u2028\u2029\"}", 14 + 2*3 + 2*7 + RecordOverheadBytes},
		// \u2028 written as an escape by the app is six bytes already.
		{"an escape stays as it is", "notes", "n1", `{"t":"\u2028"}`, 14 + 2*7 + RecordOverheadBytes},
		// An id counts as the encoder writes it: \u0001, \" and \u2028.
		{"an id with characters that are escaped", "notes", "a\x01\"\u2028", `{}`, 2 + 2*(5+1+6+2+6) + RecordOverheadBytes},
	}
	for _, tt := range tests {
		if got := SizeOf(tt.table, tt.rowID, []byte(tt.data)); got != int64(tt.want) {
			t.Errorf("%s: SizeOf = %d, want %d", tt.name, got, tt.want)
		}
	}
}
