package syncer

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
)

const userID = "6f1c2a52-8f0e-4a4b-9d59-6a0f4d7d2b11"

var devices = []string{
	"11111111-1111-4111-8111-111111111111",
	"22222222-2222-4222-8222-222222222222",
	"33333333-3333-4333-8333-333333333333",
	"44444444-4444-4444-8444-444444444444",
}

// newTestSyncer returns a Syncer over a fresh SQLite file with one user.
func newTestSyncer(t *testing.T) (*Syncer, *store.Store) {
	t.Helper()
	st, err := store.Open("", filepath.Join(t.TempDir(), "test.db"))
	if err != nil {
		t.Fatalf("store.Open: %v", err)
	}
	t.Cleanup(func() { st.Close() })
	ctx := context.Background()
	if err := st.Migrate(ctx); err != nil {
		t.Fatalf("Migrate: %v", err)
	}
	now := time.Now().UTC()
	if err := st.CreateUser(ctx, &store.User{ID: userID, Email: "a@b.co", PasswordHash: "x", CreatedAt: now, UpdatedAt: now}); err != nil {
		t.Fatalf("CreateUser: %v", err)
	}
	return New(st, Config{}), st
}

func limit(n int) *int { return &n }

// Several devices syncing at the same moment must still give every write
// its own seq, with no gaps and no repeats.
func TestConcurrentSyncsTakeDistinctSeqs(t *testing.T) {
	s, st := newTestSyncer(t)
	ctx := context.Background()
	const batches, perBatch = 5, 10

	var wg sync.WaitGroup
	for d, device := range devices {
		wg.Go(func() {
			for b := range batches {
				changes := make([]Change, perBatch)
				for i := range changes {
					changes[i] = Change{
						Table: "water_logs", ID: fmt.Sprintf("d%d-b%d-r%d", d, b, i),
						UpdatedAt: 100, Data: json.RawMessage(`{"ml":250}`),
					}
				}
				if _, err := s.Sync(ctx, userID, Request{DeviceID: device, Changes: changes}); err != nil {
					t.Errorf("Sync: %v", err)
					return
				}
			}
		})
	}
	wg.Wait()

	records, err := st.RecordsInRange(ctx, userID, "", 0, math.MaxInt64)
	if err != nil {
		t.Fatalf("RecordsInRange: %v", err)
	}
	want := len(devices) * batches * perBatch
	if len(records) != want {
		t.Fatalf("records = %d, want %d", len(records), want)
	}
	for i, r := range records {
		if r.Seq != int64(i+1) {
			t.Fatalf("record %d has seq %d, want %d: seqs must run 1, 2, 3... without gaps", i, r.Seq, i+1)
		}
	}
}

// A page stops early when its rows add up to more than maxPullBytes, and
// the rest arrive with the next call.
func TestPullStopsAtByteBudget(t *testing.T) {
	s, _ := newTestSyncer(t)
	ctx := context.Background()

	// Three rows of a million bytes: two fit in maxPullBytes (2 MiB), the
	// third would not.
	blob := strings.Repeat("x", 1_000_000)
	changes := make([]Change, 3)
	for i := range changes {
		changes[i] = Change{Table: "notes", ID: fmt.Sprint(i), UpdatedAt: 100, Data: json.RawMessage(`{"text":"` + blob + `"}`)}
	}
	if _, err := s.Sync(ctx, userID, Request{DeviceID: devices[0], Changes: changes}); err != nil {
		t.Fatalf("push: %v", err)
	}

	first, err := s.Sync(ctx, userID, Request{DeviceID: devices[1], Limit: limit(MaxLimit)})
	if err != nil {
		t.Fatalf("first pull: %v", err)
	}
	if len(first.Changes) != 2 || !first.More || first.Cursor != 2 {
		t.Fatalf("first pull: %d changes, more %v, cursor %d; want 2, true, 2", len(first.Changes), first.More, first.Cursor)
	}
	second, err := s.Sync(ctx, userID, Request{DeviceID: devices[1], Cursor: first.Cursor, Limit: limit(MaxLimit)})
	if err != nil {
		t.Fatalf("second pull: %v", err)
	}
	if len(second.Changes) != 1 || second.More || second.Cursor != 3 {
		t.Fatalf("second pull: %d changes, more %v, cursor %d; want 1, false, 3", len(second.Changes), second.More, second.Cursor)
	}
}

func TestSyncUnknownUser(t *testing.T) {
	s, _ := newTestSyncer(t)
	_, err := s.Sync(context.Background(), "00000000-0000-4000-8000-000000000000", Request{DeviceID: devices[0]})
	if !errors.Is(err, store.ErrNotFound) {
		t.Fatalf("Sync for a missing user: err = %v, want store.ErrNotFound", err)
	}
}

// Changes decodes a list one change at a time and gives up at the first
// change too many, so a body of hundreds of thousands of tiny elements
// costs no more memory than MaxChanges changes.
func TestChangesStopsAtTheFirstChangeTooMany(t *testing.T) {
	tests := []struct {
		name     string
		elements string // one element, repeated
		count    int
		wantCode string // a ValidationError's code; empty means no error
	}{
		{"exactly the limit", `{}`, MaxChanges, ""},
		{"one too many", `{}`, MaxChanges + 1, "too_many_changes"},
		{"hundreds of thousands of empty objects", `{}`, 600_000, "too_many_changes"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			body := `{"changes":[` + strings.TrimSuffix(strings.Repeat(tt.elements+",", tt.count), ",") + `]}`
			var req Request
			err := json.Unmarshal([]byte(body), &req)
			if tt.wantCode == "" {
				if err != nil || len(req.Changes) != tt.count {
					t.Fatalf("decoded %d changes, err %v; want %d and no error", len(req.Changes), err, tt.count)
				}
				return
			}
			var validation *ValidationError
			if !errors.As(err, &validation) || validation.Code != tt.wantCode {
				t.Fatalf("err = %v, want a ValidationError %q", err, tt.wantCode)
			}
			if len(req.Changes) > MaxChanges {
				t.Errorf("decoded %d changes before giving up, want at most %d", len(req.Changes), MaxChanges)
			}
		})
	}
}

func TestChangesDecoding(t *testing.T) {
	var c Changes
	if err := json.Unmarshal([]byte(`null`), &c); err != nil || len(c) != 0 {
		t.Errorf("null: %d changes, err %v; want none", len(c), err)
	}
	if err := json.Unmarshal([]byte(`[{"table":"t","id":"1"},{"table":"t","id":"2"}]`), &c); err != nil || len(c) != 2 || c[1].ID != "2" {
		t.Fatalf("two changes: %+v, err %v", c, err)
	}
	// Decoding again replaces the list instead of adding to it.
	if err := json.Unmarshal([]byte(`[{"table":"t","id":"3"}]`), &c); err != nil || len(c) != 1 || c[0].ID != "3" {
		t.Errorf("decoding into a used list: %+v, err %v; want only id 3", c, err)
	}

	// Elements that are not changes end the decoding at the first one,
	// with the element's place in the error.
	var typeErr *json.UnmarshalTypeError
	err := json.Unmarshal([]byte(`[{"table":"t"},0,0,0]`), &c)
	if !errors.As(err, &typeErr) || !strings.HasPrefix(typeErr.Field, "changes[1]") {
		t.Errorf("[{...},0,0,0]: err = %v, want a type error for changes[1]", err)
	}
	err = json.Unmarshal([]byte(`[{"table":"t","updated_at":"soon"}]`), &c)
	if !errors.As(err, &typeErr) || typeErr.Field != "changes[0].updated_at" {
		t.Errorf("updated_at as text: err = %v, want a type error for changes[0].updated_at", err)
	}
	if err := json.Unmarshal([]byte(`{}`), &c); !errors.As(err, &typeErr) {
		t.Errorf("an object: err = %v, want a type error", err)
	}
}

// The point of Changes: refusing a long list costs little memory. Decoded
// as a plain []Change, the 600,000 empty changes below take over 200 MB.
func TestChangesRefusesLongListsCheaply(t *testing.T) {
	body := []byte(`{"changes":[` + strings.TrimSuffix(strings.Repeat(`{},`, 600_000), ",") + `]}`)

	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	var req Request
	err := json.Unmarshal(body, &req)
	runtime.ReadMemStats(&after)

	var validation *ValidationError
	if !errors.As(err, &validation) || validation.Code != "too_many_changes" {
		t.Fatalf("err = %v, want too_many_changes", err)
	}
	if allocated := after.TotalAlloc - before.TotalAlloc; allocated > 16<<20 {
		t.Errorf("decoding allocated %d MB, want under 16 MB", allocated>>20)
	}
}

// At most MaxConcurrentSyncs syncs run their transaction at once. One more
// waits for a free slot, and gives up with ErrBusy if none frees in time,
// so the database connections beyond those slots stay free for everyone
// else.
func TestSyncWaitsForAFreeSlot(t *testing.T) {
	s, _ := newTestSyncer(t)
	ctx := context.Background()
	s.slotWait = 50 * time.Millisecond
	for range MaxConcurrentSyncs {
		s.slots <- struct{}{} // every slot taken, as if by other syncs
	}

	if _, err := s.Sync(ctx, userID, Request{DeviceID: devices[0]}); !errors.Is(err, ErrBusy) {
		t.Fatalf("Sync with every slot taken: err = %v, want ErrBusy", err)
	}
	cancelled, cancel := context.WithCancel(ctx)
	cancel()
	if _, err := s.Sync(cancelled, userID, Request{DeviceID: devices[0]}); !errors.Is(err, ErrBusy) {
		t.Fatalf("Sync of a cancelled request: err = %v, want ErrBusy", err)
	}

	// A slot that frees while a sync waits goes to that sync.
	s.slotWait = 10 * time.Second
	time.AfterFunc(20*time.Millisecond, func() { <-s.slots })
	if _, err := s.Sync(ctx, userID, Request{DeviceID: devices[0]}); err != nil {
		t.Fatalf("Sync after a slot freed: %v", err)
	}
	// And it gave its slot back: one is free again.
	select {
	case s.slots <- struct{}{}:
	default:
		t.Error("the sync kept its slot after it finished")
	}
}

// The page budget counts bytes, not characters. Devanagari letters take
// three bytes each in UTF-8, so these rows are 900 KB but only 300,000
// characters: counted in characters, six would seem to fit in one 2 MiB
// page, three times what the page may hold.
func TestPullBudgetCountsBytes(t *testing.T) {
	s, _ := newTestSyncer(t)
	ctx := context.Background()

	data := `{"text":"` + strings.Repeat("क", 300_000) + `"}`
	if len(data) <= 900_000 || utf8.RuneCountInString(data) > 300_100 {
		t.Fatalf("the row is %d bytes and %d characters", len(data), utf8.RuneCountInString(data))
	}
	changes := make([]Change, 6)
	for i := range changes {
		changes[i] = Change{Table: "journal_entries", ID: fmt.Sprint(i), UpdatedAt: 100, Data: json.RawMessage(data)}
	}
	if _, err := s.Sync(ctx, userID, Request{DeviceID: devices[0], Changes: changes}); err != nil {
		t.Fatalf("push: %v", err)
	}

	page, err := s.Sync(ctx, userID, Request{DeviceID: devices[1], Limit: limit(MaxLimit)})
	if err != nil {
		t.Fatalf("pull: %v", err)
	}
	total := 0
	for _, ch := range page.Changes {
		total += len(ch.Data)
	}
	// 2 × 900,011 bytes fit in 2,097,152; a third would not.
	if len(page.Changes) != 2 || !page.More || total > maxPullBytes {
		t.Fatalf("pulled %d rows, %d bytes, more %v; want 2 rows within %d bytes and more", len(page.Changes), total, page.More, maxPullBytes)
	}
}

// The storage limit counts what the account's records cost, as
// store.SizeOf works it out, across the whole account. A push that makes
// the account bigger than the limit is refused whole; one that keeps or
// shrinks its size always passes, even over the limit.
func TestQuota(t *testing.T) {
	s, st := newTestSyncer(t)
	ctx := context.Background()
	// A row with size bytes of data, in three-byte letters.
	row := func(id string, updatedAt int64, size int) Change {
		return Change{Table: "notes", ID: id, UpdatedAt: updatedAt, Data: json.RawMessage(`{"t":"` + strings.Repeat("क", (size-8)/3) + `"}`)}
	}
	// What such a row costs: its data, "notes" and its one-letter id
	// twice, and the overhead.
	cost := func(size int) int64 { return int64(size + 2*6 + store.RecordOverheadBytes) }
	push := func(s *Syncer, changes ...Change) error {
		_, err := s.Sync(ctx, userID, Request{DeviceID: devices[0], Limit: limit(0), Changes: changes})
		return err
	}

	stored := 3 * cost(302)
	s.maxAccountBytes = stored + 100
	if err := push(s, row("a", 100, 302), row("b", 100, 302), row("c", 100, 302)); err != nil {
		t.Fatalf("%d bytes under a limit of %d: %v", stored, s.maxAccountBytes, err)
	}
	var quota *QuotaError
	if err := push(s, row("d", 100, 101)); !errors.As(err, &quota) || quota.Limit != s.maxAccountBytes {
		t.Fatalf("%d bytes more: err = %v, want a QuotaError of %d", cost(101), err, s.maxAccountBytes)
	}
	if used, _ := st.StoredBytes(ctx, userID); used != stored {
		t.Errorf("stored %d bytes after the refused push, want %d", used, stored)
	}

	// The limit drops below what is stored: growing is refused, an edit
	// that shrinks a row passes.
	s.maxAccountBytes = stored - 500
	if err := push(s, row("a", 200, 305)); !errors.As(err, &quota) {
		t.Errorf("a row growing over the limit: err = %v, want a QuotaError", err)
	}
	if err := push(s, row("a", 200, 32)); err != nil {
		t.Errorf("a row shrinking over the limit: %v", err)
	}
	if used, want := mustStoredBytes(t, st), 2*cost(302)+cost(32); used != want {
		t.Errorf("stored %d bytes, want %d", used, want)
	}
}

func mustStoredBytes(t *testing.T, st *store.Store) int64 {
	t.Helper()
	used, err := st.StoredBytes(context.Background(), userID)
	if err != nil {
		t.Fatalf("StoredBytes: %v", err)
	}
	return used
}

// Rows with next to no data still count what they cost. Here each row is
// "{}" with an id of 128 four-byte characters: 2 bytes of data, but over a
// kilobyte in the database, where the id is stored twice (in the row and
// in the primary key's index). Counted by their data alone, a 4 MB limit
// would allow two million of them, several gigabytes of database.
func TestQuotaCountsTinyRows(t *testing.T) {
	s, st := newTestSyncer(t)
	s.maxAccountBytes = 4 << 20
	ctx := context.Background()
	// Row n's id: a character of its own, then 127 more, all four bytes
	// long (U+10000 and up), so every id is 128 characters and 512 bytes.
	longID := func(n int) string {
		return string(rune(0x10000+n)) + strings.Repeat("𝄞", MaxIDLength-1)
	}
	perRow := store.SizeOf("notes", longID(0), []byte(`{}`))
	if want := int64(2 + 2*(5+512) + store.RecordOverheadBytes); perRow != want {
		t.Fatalf("a row costs %d, want %d", perRow, want)
	}

	pushes := 0
	for {
		changes := make([]Change, MaxChanges)
		for i := range changes {
			changes[i] = Change{Table: "notes", ID: longID(pushes*MaxChanges + i), UpdatedAt: 100, Data: json.RawMessage(`{}`)}
		}
		_, err := s.Sync(ctx, userID, Request{DeviceID: devices[0], Limit: limit(0), Changes: changes})
		var quota *QuotaError
		if errors.As(err, &quota) {
			break
		}
		if err != nil {
			t.Fatalf("push %d: %v", pushes, err)
		}
		pushes++
		if pushes > 20 {
			t.Fatal("the limit never stopped the pushes")
		}
	}
	// 500 rows of about 1,236 bytes are some 618 KB a push, so the
	// seventh push would pass 4 MB.
	if pushes != 6 {
		t.Errorf("%d pushes passed, want 6", pushes)
	}
	if used := mustStoredBytes(t, st); used > s.maxAccountBytes {
		t.Errorf("the account holds %d bytes, over its limit of %d", used, s.maxAccountBytes)
	}
}

// Export reads the account in pages and hands over every record. A row
// that a sync rewrites while the export runs comes again, newer, later
// on; no row is missed.
func TestExportWhileSyncing(t *testing.T) {
	s, _ := newTestSyncer(t)
	ctx := context.Background()
	const rows = 2*exportPageRows + 10
	for start := 0; start < rows; start += MaxChanges {
		var changes []Change
		for i := start; i < min(start+MaxChanges, rows); i++ {
			changes = append(changes, Change{Table: "water_logs", ID: fmt.Sprint(i), UpdatedAt: 100, Data: json.RawMessage(`{"ml":250}`)})
		}
		if _, err := s.Sync(ctx, userID, Request{DeviceID: devices[0], Changes: changes}); err != nil {
			t.Fatalf("push: %v", err)
		}
	}

	var got []Change
	err := s.Export(ctx, userID, func(ch Change) error {
		if len(got) == 0 {
			// Between pages, another phone edits the first row, which the
			// export has passed, and the last one, which it has not.
			// SQLite has a single connection here, so this sync would wait
			// forever if the export held on to it while handing out rows.
			edits := []Change{
				{Table: "water_logs", ID: "0", UpdatedAt: 200, Data: json.RawMessage(`{"ml":300}`)},
				{Table: "water_logs", ID: fmt.Sprint(rows - 1), UpdatedAt: 200, Data: json.RawMessage(`{"ml":300}`)},
			}
			if _, err := s.Sync(ctx, userID, Request{DeviceID: devices[1], Changes: edits}); err != nil {
				return err
			}
		}
		got = append(got, ch)
		return nil
	})
	if err != nil {
		t.Fatalf("Export: %v", err)
	}

	newest := map[string]Change{}
	for _, ch := range got {
		newest[ch.ID] = ch // later copies are newer
	}
	if len(newest) != rows {
		t.Fatalf("export has %d distinct rows, want %d", len(newest), rows)
	}
	if len(got) != rows+1 {
		t.Errorf("export has %d records, want %d: the first row twice, the last once", len(got), rows+1)
	}
	for _, id := range []string{"0", fmt.Sprint(rows - 1)} {
		if newest[id].UpdatedAt != 200 {
			t.Errorf("row %s ends at updated_at %d, want the edit's 200", id, newest[id].UpdatedAt)
		}
	}

	// An error from the callback ends the export with that error.
	stop := errors.New("stop")
	calls := 0
	err = s.Export(ctx, userID, func(Change) error { calls++; return stop })
	if !errors.Is(err, stop) || calls != 1 {
		t.Errorf("Export with a failing callback: err %v after %d calls, want stop after 1", err, calls)
	}
}

// An account deleted while its export runs takes its records with it. The
// export then fails instead of ending as if those were all there was.
func TestExportOfAnAccountDeletedMeanwhile(t *testing.T) {
	s, st := newTestSyncer(t)
	ctx := context.Background()
	changes := []Change{
		{Table: "water_logs", ID: "1", UpdatedAt: 100, Data: json.RawMessage(`{"ml":250}`)},
		{Table: "water_logs", ID: "2", UpdatedAt: 100, Data: json.RawMessage(`{"ml":250}`)},
	}
	if _, err := s.Sync(ctx, userID, Request{DeviceID: devices[0], Changes: changes}); err != nil {
		t.Fatalf("push: %v", err)
	}
	calls := 0
	err := s.Export(ctx, userID, func(Change) error {
		calls++
		if calls == 1 {
			return st.DeleteUser(ctx, userID) // from another phone, say
		}
		return nil
	})
	if !errors.Is(err, store.ErrNotFound) {
		t.Fatalf("Export of an account deleted meanwhile: err %v after %d records, want ErrNotFound", err, calls)
	}
}

func TestFitPage(t *testing.T) {
	sizes := func(n ...int64) []store.RecordSize {
		out := make([]store.RecordSize, len(n))
		for i, size := range n {
			out[i] = store.RecordSize{Seq: int64(i + 1), Size: size}
		}
		return out
	}
	tests := []struct {
		name   string
		sizes  []store.RecordSize
		limit  int
		budget int64
		want   int
	}{
		{"all fit", sizes(1, 2, 3), 10, 10, 3},
		{"the limit stops it", sizes(1, 2, 3), 2, 10, 2},
		{"the budget stops it", sizes(4, 4, 4), 10, 10, 2},
		{"exactly the budget", sizes(5, 5, 5), 10, 10, 2},
		{"one big row still passes", sizes(50, 1), 10, 10, 1},
		{"a limit of 0 takes none", sizes(1), 0, 10, 0},
		{"no rows", nil, 10, 10, 0},
	}
	for _, tt := range tests {
		if got := fitPage(tt.sizes, tt.limit, tt.budget); got != tt.want {
			t.Errorf("%s: fitPage = %d, want %d", tt.name, got, tt.want)
		}
	}
}
