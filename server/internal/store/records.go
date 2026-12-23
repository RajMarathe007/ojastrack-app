package store

import (
	"context"

	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

// RecordKey names one row of the app: its table and its id.
type RecordKey struct {
	Table string
	RowID string
}

// RecordVersion is what a push needs to know about a stored record: its
// updated_at, to decide whether a change is newer, and its size (see
// SizeOf), to work out how much a change makes the account grow.
type RecordVersion struct {
	UpdatedAt int64
	Size      int64
}

// RecordSize is the seq and size (see SizeOf) of one record, read without
// the data itself.
type RecordSize struct {
	Seq  int64
	Size int64
}

// RecordVersions returns the stored version of each key that has a record.
// Keys without a record are missing from the map.
func (s *Store) RecordVersions(ctx context.Context, userID string, keys []RecordKey) (map[RecordKey]RecordVersion, error) {
	versions := make(map[RecordKey]RecordVersion, len(keys))
	if len(keys) == 0 {
		return versions, nil
	}

	// One query for every key, whatever tables they name:
	// "(tbl, row_id) IN ((?, ?), (?, ?), ...)" compares pairs, and works the
	// same on Postgres and SQLite. GORM writes a [][]any as that list of
	// pairs. One query per table would let a request that names 500
	// different tables run 500 queries while it holds the user's lock.
	pairs := make([][]any, len(keys))
	for i, k := range keys {
		pairs[i] = []any{k.Table, k.RowID}
	}
	var rows []Record
	err := s.db.WithContext(ctx).
		Select("tbl", "row_id", "updated_at", sizeSQL+" AS size").
		Where("user_id = ? AND (tbl, row_id) IN ?", userID, pairs).
		Find(&rows).Error
	if err != nil {
		return nil, check("read record versions", err)
	}
	for _, r := range rows {
		versions[RecordKey{Table: r.Table, RowID: r.RowID}] = RecordVersion{UpdatedAt: r.UpdatedAt, Size: r.Size}
	}
	return versions, nil
}

// StoredBytes returns the sum of the sizes (see SizeOf) of all the user's
// records, deleted rows included. It reads every record's size column, so
// its cost grows with the number of records; SizeOf counts at least
// RecordOverheadBytes for each, so an account within the default 100 MB
// storage limit has about half a million records at most.
func (s *Store) StoredBytes(ctx context.Context, userID string) (int64, error) {
	var total int64
	// SUM of nothing is NULL, hence COALESCE. Postgres sums bigints into a
	// numeric; the CAST makes it a plain integer for both databases.
	err := s.db.WithContext(ctx).
		Model(&Record{}).
		Select("CAST(COALESCE(SUM("+sizeSQL+"), 0) AS BIGINT)").
		Where("user_id = ?", userID).
		Scan(&total).Error
	return total, check("sum record sizes", err)
}

// UpsertRecords inserts the records, replacing any stored record with the
// same key. Each key may appear only once: Postgres refuses to update the
// same row twice in one statement.
func (s *Store) UpsertRecords(ctx context.Context, records []Record) error {
	if len(records) == 0 {
		return nil
	}
	err := s.db.WithContext(ctx).
		Clauses(clause.OnConflict{
			Columns:   []clause.Column{{Name: "user_id"}, {Name: "tbl"}, {Name: "row_id"}},
			DoUpdates: clause.AssignmentColumns([]string{"updated_at", "deleted", "data", "size", "seq", "device_id"}),
		}).
		Create(&records).Error
	return check("upsert records", err)
}

// NextRecordSizes returns, lowest seq first, the seq and size (see SizeOf)
// of up to n records of the user with seq > after. It leaves out the
// records whose latest version came from deviceID; an empty deviceID
// leaves out none.
func (s *Store) NextRecordSizes(ctx context.Context, userID, deviceID string, after int64, n int) ([]RecordSize, error) {
	var sizes []RecordSize
	err := s.userRecords(ctx, userID, deviceID).
		Select("seq, "+sizeSQL+" AS size").
		Where("seq > ?", after).
		Order("seq").
		Limit(n).
		Scan(&sizes).Error
	return sizes, check("read record sizes", err)
}

// RecordsInRange returns, lowest seq first, the user's records with
// after < seq <= upTo. It leaves out the records whose latest version came
// from deviceID; an empty deviceID leaves out none.
func (s *Store) RecordsInRange(ctx context.Context, userID, deviceID string, after, upTo int64) ([]Record, error) {
	var records []Record
	err := s.userRecords(ctx, userID, deviceID).
		Where("seq > ? AND seq <= ?", after, upTo).
		Order("seq").
		Find(&records).Error
	return records, check("read records", err)
}

// userRecords starts a query on the user's records, without those whose
// latest version came from deviceID unless deviceID is empty. GORM joins
// each Where to the ones before it with AND.
func (s *Store) userRecords(ctx context.Context, userID, deviceID string) *gorm.DB {
	q := s.db.WithContext(ctx).Model(&Record{}).Where("user_id = ?", userID)
	if deviceID != "" {
		// Only with a device id: device_id is a uuid column in Postgres,
		// and comparing it with '' would be an error there.
		q = q.Where("device_id <> ?", deviceID)
	}
	return q
}

// CountRecords returns how many records the user has, deleted rows included.
func (s *Store) CountRecords(ctx context.Context, userID string) (int64, error) {
	var n int64
	err := s.db.WithContext(ctx).Model(&Record{}).Where("user_id = ?", userID).Count(&n).Error
	return n, check("count records", err)
}
