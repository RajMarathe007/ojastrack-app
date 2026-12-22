package store

import (
	"context"
	"errors"
	"path/filepath"
	"testing"
	"time"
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
