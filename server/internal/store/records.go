package store

import (
	"context"

	"gorm.io/gorm/clause"
)

// RecordKey names one row of the app: its table and its id.
type RecordKey struct {
	Table string
	RowID string
}

// RecordSize is the seq and data length of one record, read without the
// data itself.
type RecordSize struct {
	Seq  int64
	Size int64
}

// RecordVersions returns the stored updated_at of each key that has a record.
// Keys without a record are missing from the map.
func (s *Store) RecordVersions(ctx context.Context, userID string, keys []RecordKey) (map[RecordKey]int64, error) {
	// One query per table keeps the SQL plain: "tbl = ? AND row_id IN (...)"
	// works the same on Postgres and SQLite, and a push rarely touches more
	// than a handful of tables.
	idsByTable := make(map[string][]string)
	for _, k := range keys {
		idsByTable[k.Table] = append(idsByTable[k.Table], k.RowID)
	}

	versions := make(map[RecordKey]int64, len(keys))
	for table, ids := range idsByTable {
		var rows []Record
		err := s.db.WithContext(ctx).
			Select("row_id", "updated_at").
			Where("user_id = ? AND tbl = ? AND row_id IN ?", userID, table, ids).
			Find(&rows).Error
		if err != nil {
			return nil, check("read record versions", err)
		}
		for _, r := range rows {
			versions[RecordKey{Table: table, RowID: r.RowID}] = r.UpdatedAt
		}
	}
	return versions, nil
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
			DoUpdates: clause.AssignmentColumns([]string{"updated_at", "deleted", "data", "seq", "device_id"}),
		}).
		Create(&records).Error
	return check("upsert records", err)
}

// NextRecordSizes returns, lowest seq first, the seq and data length of up
// to n records of the user with seq > after, leaving out the records whose
// latest version came from deviceID.
func (s *Store) NextRecordSizes(ctx context.Context, userID, deviceID string, after int64, n int) ([]RecordSize, error) {
	var sizes []RecordSize
	err := s.db.WithContext(ctx).
		Model(&Record{}).
		Select("seq, length(data) AS size").
		Where("user_id = ? AND seq > ? AND device_id <> ?", userID, after, deviceID).
		Order("seq").
		Limit(n).
		Scan(&sizes).Error
	return sizes, check("read record sizes", err)
}

// RecordsInRange returns, lowest seq first, the user's records with
// after < seq <= upTo, leaving out the records whose latest version came
// from deviceID.
func (s *Store) RecordsInRange(ctx context.Context, userID, deviceID string, after, upTo int64) ([]Record, error) {
	var records []Record
	err := s.db.WithContext(ctx).
		Where("user_id = ? AND seq > ? AND seq <= ? AND device_id <> ?", userID, after, upTo, deviceID).
		Order("seq").
		Find(&records).Error
	return records, check("read records", err)
}

// AllRecords returns every record of the user, deleted rows included,
// lowest seq first.
func (s *Store) AllRecords(ctx context.Context, userID string) ([]Record, error) {
	var records []Record
	err := s.db.WithContext(ctx).Where("user_id = ?", userID).Order("seq").Find(&records).Error
	return records, check("read all records", err)
}

// CountRecords returns how many records the user has, deleted rows included.
func (s *Store) CountRecords(ctx context.Context, userID string) (int64, error) {
	var n int64
	err := s.db.WithContext(ctx).Model(&Record{}).Where("user_id = ?", userID).Count(&n).Error
	return n, check("count records", err)
}
