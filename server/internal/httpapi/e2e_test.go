package httpapi_test

import (
	"encoding/json"
	"maps"
	"slices"
	"testing"

	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

// device is a phone running the app, reduced to what sync needs: its rows,
// the changes it has not pushed yet, and its cursor.
type device struct {
	s      *server
	id     string
	token  string
	cursor int64
	rows   map[string]syncer.Change // every row on the phone, by "table/id"
	outbox map[string]syncer.Change // rows changed since the last sync
}

func newDevice(s *server, id, token string) *device {
	return &device{s: s, id: id, token: token, rows: map[string]syncer.Change{}, outbox: map[string]syncer.Change{}}
}

// edit changes a row on the phone, as the app does when the person edits
// something, and queues it for the next sync.
func (d *device) edit(table, id string, at int64, data string) {
	c := syncer.Change{Table: table, ID: id, UpdatedAt: at, Data: json.RawMessage(data)}
	d.rows[table+"/"+id], d.outbox[table+"/"+id] = c, c
}

// remove soft-deletes a row on the phone.
func (d *device) remove(table, id string, at int64) {
	c := syncer.Change{Table: table, ID: id, UpdatedAt: at, Deleted: true, Data: json.RawMessage(`{"deleted_at":` + jsonNumber(at) + `}`)}
	d.rows[table+"/"+id], d.outbox[table+"/"+id] = c, c
}

// sync pushes the outbox, then keeps pulling while the server says more
// changes wait. A small limit makes it page through the cursor.
func (d *device) sync() {
	d.s.t.Helper()
	var push []syncer.Change
	for _, key := range slices.Sorted(maps.Keys(d.outbox)) {
		push = append(push, d.outbox[key])
	}
	for {
		res := d.s.sync(d.token, map[string]any{"device_id": d.id, "cursor": d.cursor, "limit": 2, "changes": push})
		for _, c := range res.Changes {
			d.apply(c.Change)
		}
		d.cursor = res.Cursor
		push = nil // pushed once; the following calls only pull
		if !res.More {
			break
		}
	}
	clear(d.outbox)
}

// apply stores a pulled row unless the phone holds a newer version: the
// same last-write-wins rule as the server.
func (d *device) apply(c syncer.Change) {
	key := c.Table + "/" + c.ID
	if local, ok := d.rows[key]; ok && local.UpdatedAt > c.UpdatedAt {
		return
	}
	d.rows[key] = c
}

// Two phones edit and delete the same rows while offline, then sync in
// turn. Afterwards both phones, the server and a third phone that starts
// from scratch must hold exactly the same rows, and each conflict must have
// gone to the newest change.
func TestTwoDevicesConverge(t *testing.T) {
	s := newServer(t)
	phone := newDevice(s, phoneA, s.register("raj@example.com").AccessToken)
	tablet := newDevice(s, phoneB, s.login("raj@example.com").AccessToken)

	// The phone starts with some data and syncs it; the tablet joins.
	phone.edit("water_logs", "w1", 100, `{"ml":250}`)
	phone.edit("meals", "m1", 100, `{"name":"Oats","protein_g":12}`)
	phone.edit("workouts", "k1", 100, `{"name":"Push day"}`)
	phone.sync()
	tablet.sync()
	if len(tablet.rows) != 3 {
		t.Fatalf("the tablet has %d rows after its first sync, want 3", len(tablet.rows))
	}

	// Both go offline and make conflicting changes.
	phone.edit("water_logs", "w1", 200, `{"ml":300}`)
	tablet.edit("water_logs", "w1", 210, `{"ml":500}`) // newer: wins
	tablet.remove("meals", "m1", 220)                  // newer than the phone's edit: the delete wins
	phone.edit("meals", "m1", 215, `{"name":"Oats","protein_g":14}`)
	phone.remove("workouts", "k1", 300) // newer than the tablet's edit: the delete wins
	tablet.edit("workouts", "k1", 250, `{"name":"Pull day"}`)
	phone.edit("app_settings", "theme", 400, `{"value":"dawn"}`) // a tie: the first to sync keeps it
	tablet.edit("app_settings", "theme", 400, `{"value":"dusk"}`)
	phone.edit("water_logs", "w2", 205, `{"ml":200}`)
	tablet.edit("study_sessions", "s1", 205, `{"minutes":45}`)

	phone.sync()
	tablet.sync()
	phone.sync()

	want := map[string]string{
		"water_logs/w1":      `{"ml":500}`,
		"meals/m1":           `{"deleted_at":220}`,
		"workouts/k1":        `{"deleted_at":300}`,
		"app_settings/theme": `{"value":"dawn"}`,
		"water_logs/w2":      `{"ml":200}`,
		"study_sessions/s1":  `{"minutes":45}`,
	}
	for name, d := range map[string]*device{"phone": phone, "tablet": tablet} {
		if got := dataByKey(d.rows); !maps.Equal(got, want) {
			t.Errorf("%s holds %v\nwant %v", name, got, want)
		}
	}
	if !maps.EqualFunc(phone.rows, tablet.rows, sameChange) {
		t.Errorf("the phones differ:\nphone  %v\ntablet %v", phone.rows, tablet.rows)
	}

	// The server's copy matches too.
	exported := map[string]syncer.Change{}
	for _, c := range decode[exportView](t, s.get("/v1/export", phone.token)).Records {
		exported[c.Table+"/"+c.ID] = c
	}
	if !maps.EqualFunc(exported, phone.rows, sameChange) {
		t.Errorf("the server holds %v\nthe phones hold %v", exported, phone.rows)
	}

	// A new phone that signs in later receives the same rows, deletes
	// included.
	newPhone := newDevice(s, phoneC, s.login("raj@example.com").AccessToken)
	newPhone.sync()
	if !maps.EqualFunc(newPhone.rows, phone.rows, sameChange) {
		t.Errorf("the new phone holds %v\nwant %v", newPhone.rows, phone.rows)
	}
}

func sameChange(a, b syncer.Change) bool {
	return a.Table == b.Table && a.ID == b.ID && a.UpdatedAt == b.UpdatedAt && a.Deleted == b.Deleted && string(a.Data) == string(b.Data)
}

// dataByKey maps each row to its JSON, for readable comparisons.
func dataByKey(rows map[string]syncer.Change) map[string]string {
	out := make(map[string]string, len(rows))
	for key, c := range rows {
		out[key] = string(c.Data)
	}
	return out
}
