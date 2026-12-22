package syncer

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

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
	return New(st, time.Now), st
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

	records, err := st.AllRecords(ctx, userID)
	if err != nil {
		t.Fatalf("AllRecords: %v", err)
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

	// Ten rows of a million bytes: eight fit in maxPullBytes (8 MiB), the
	// ninth would not.
	blob := strings.Repeat("x", 1_000_000)
	changes := make([]Change, 10)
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
	if len(first.Changes) != 8 || !first.More || first.Cursor != 8 {
		t.Fatalf("first pull: %d changes, more %v, cursor %d; want 8, true, 8", len(first.Changes), first.More, first.Cursor)
	}
	second, err := s.Sync(ctx, userID, Request{DeviceID: devices[1], Cursor: first.Cursor, Limit: limit(MaxLimit)})
	if err != nil {
		t.Fatalf("second pull: %v", err)
	}
	if len(second.Changes) != 2 || second.More || second.Cursor != 10 {
		t.Fatalf("second pull: %d changes, more %v, cursor %d; want 2, false, 10", len(second.Changes), second.More, second.Cursor)
	}
}

func TestSyncUnknownUser(t *testing.T) {
	s, _ := newTestSyncer(t)
	_, err := s.Sync(context.Background(), "00000000-0000-4000-8000-000000000000", Request{DeviceID: devices[0]})
	if !errors.Is(err, store.ErrNotFound) {
		t.Fatalf("Sync for a missing user: err = %v, want store.ErrNotFound", err)
	}
}
