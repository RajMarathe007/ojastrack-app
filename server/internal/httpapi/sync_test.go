package httpapi_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/RajMarathe007/ojastrack-app/server/internal/store"
	"github.com/RajMarathe007/ojastrack-app/server/internal/syncer"
)

func TestSyncLastWriteWins(t *testing.T) {
	tests := []struct {
		name         string
		incoming     map[string]any // phone B's version of the row phone A stored at updated_at 100
		wantAccepted int
		wantDeleted  bool
		wantData     string
	}{
		{"newer edit wins", change("water_logs", "w1", 101, `{"ml":500}`), 1, false, `{"ml":500}`},
		{"equal edit is ignored", change("water_logs", "w1", 100, `{"ml":500}`), 0, false, `{"ml":250}`},
		{"older edit is ignored", change("water_logs", "w1", 99, `{"ml":500}`), 0, false, `{"ml":250}`},
		{"newer delete wins", deletion("water_logs", "w1", 101), 1, true, `{"deleted_at":101}`},
		{"older delete is ignored", deletion("water_logs", "w1", 99), 0, false, `{"ml":250}`},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			s := newServer(t)
			token := s.register("raj@example.com").AccessToken
			s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{change("water_logs", "w1", 100, `{"ml":250}`)}})

			res := s.sync(token, map[string]any{"device_id": phoneB, "changes": []any{tt.incoming}})
			if res.Accepted != tt.wantAccepted || res.Ignored != 1-tt.wantAccepted {
				t.Errorf("accepted %d, ignored %d; want %d, %d", res.Accepted, res.Ignored, tt.wantAccepted, 1-tt.wantAccepted)
			}

			records := decode[exportView](t, s.get("/v1/export", token)).Records
			if len(records) != 1 {
				t.Fatalf("export has %d records, want 1", len(records))
			}
			if got := records[0]; got.Deleted != tt.wantDeleted || string(got.Data) != tt.wantData {
				t.Errorf("stored row: deleted %v, data %s; want %v, %s", got.Deleted, got.Data, tt.wantDeleted, tt.wantData)
			}
		})
	}
}

// When one request changes the same row twice, the changes are applied in
// order, as if sent one by one.
func TestSyncSameRowTwiceInOneRequest(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken

	res := s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{
		change("water_logs", "w1", 100, `{"ml":250}`),
		change("water_logs", "w1", 200, `{"ml":300}`), // newer: replaces the first
		change("water_logs", "w1", 150, `{"ml":999}`), // older than the second: ignored
		change("water_logs", "w2", 100, `{"ml":100}`),
	}})
	if res.Accepted != 3 || res.Ignored != 1 {
		t.Errorf("accepted %d, ignored %d; want 3, 1", res.Accepted, res.Ignored)
	}

	pulled := s.sync(token, map[string]any{"device_id": phoneB})
	if len(pulled.Changes) != 2 {
		t.Fatalf("pulled %d changes, want 2 (one per row): %+v", len(pulled.Changes), pulled.Changes)
	}
	if got := pulled.Changes[0]; got.ID != "w1" || got.UpdatedAt != 200 || string(got.Data) != `{"ml":300}` {
		t.Errorf("w1 = %+v (data %s), want the version from 200", got, got.Data)
	}
	if pulled.Changes[0].Seq != 1 || pulled.Changes[1].Seq != 2 || pulled.Cursor != 2 {
		t.Errorf("seqs %d, %d and cursor %d; want 1, 2 and 2", pulled.Changes[0].Seq, pulled.Changes[1].Seq, pulled.Cursor)
	}
}

func TestSyncPullPaging(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken
	var changes []any
	for i := 1; i <= 5; i++ {
		changes = append(changes, change("water_logs", fmt.Sprint("w", i), 100, `{"ml":250}`))
	}
	s.sync(token, map[string]any{"device_id": phoneA, "changes": changes})

	// Phone B pulls two at a time, following the cursor.
	pages := []struct {
		wantIDs    []string
		wantCursor int64
		wantMore   bool
	}{
		{[]string{"w1", "w2"}, 2, true},
		{[]string{"w3", "w4"}, 4, true},
		{[]string{"w5"}, 5, false},
		{[]string{}, 5, false}, // nothing new: the cursor stays
	}
	cursor := int64(0)
	for i, page := range pages {
		res := s.sync(token, map[string]any{"device_id": phoneB, "cursor": cursor, "limit": 2})
		if got := ids(res.Changes); strings.Join(got, ",") != strings.Join(page.wantIDs, ",") {
			t.Errorf("page %d: ids %v, want %v", i, got, page.wantIDs)
		}
		if res.Cursor != page.wantCursor || res.More != page.wantMore {
			t.Errorf("page %d: cursor %d, more %v; want %d, %v", i, res.Cursor, res.More, page.wantCursor, page.wantMore)
		}
		for j, c := range res.Changes {
			if c.Seq <= cursor || (j > 0 && c.Seq <= res.Changes[j-1].Seq) {
				t.Errorf("page %d: seqs out of order: %+v", i, res.Changes)
			}
		}
		cursor = res.Cursor
	}

	// Without a limit, the default of 500 brings everything at once.
	res := s.sync(token, map[string]any{"device_id": phoneC})
	if len(res.Changes) != 5 || res.Cursor != 5 || res.More {
		t.Errorf("default limit: %d changes, cursor %d, more %v; want 5, 5, false", len(res.Changes), res.Cursor, res.More)
	}
}

// A device never gets back the rows it wrote itself, but its cursor still
// moves past them.
func TestSyncLeavesOutOwnRecords(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken

	// Phone A pushes two rows and pulls in the same request: nothing comes
	// back, yet the cursor moves to 2.
	a := s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{
		change("water_logs", "w1", 100, `{"ml":250}`),
		change("water_logs", "w2", 100, `{"ml":250}`),
	}})
	if a.Accepted != 2 || len(a.Changes) != 0 || a.Cursor != 2 || a.More {
		t.Fatalf("phone A: %+v; want 2 accepted, no changes, cursor 2, no more", a)
	}

	// Phone B pushes a row and gets A's two.
	b := s.sync(token, map[string]any{"device_id": phoneB, "changes": []any{change("meals", "m1", 100, `{"name":"Oats"}`)}})
	if got := ids(b.Changes); strings.Join(got, ",") != "w1,w2" || b.Cursor != 3 {
		t.Fatalf("phone B: ids %v, cursor %d; want w1,w2 and 3", got, b.Cursor)
	}

	// Phone A gets only B's row.
	a = s.sync(token, map[string]any{"device_id": phoneA, "cursor": a.Cursor})
	if got := ids(a.Changes); strings.Join(got, ",") != "m1" || a.Cursor != 3 {
		t.Fatalf("phone A: ids %v, cursor %d; want m1 and 3", got, a.Cursor)
	}

	// B edits A's row: it is B's now, so it goes to A and not back to B.
	b = s.sync(token, map[string]any{"device_id": phoneB, "cursor": b.Cursor, "changes": []any{change("water_logs", "w1", 200, `{"ml":400}`)}})
	if len(b.Changes) != 0 || b.Cursor != 4 {
		t.Fatalf("phone B after its edit: %+v", b)
	}
	a = s.sync(token, map[string]any{"device_id": phoneA, "cursor": a.Cursor})
	if len(a.Changes) != 1 || string(a.Changes[0].Data) != `{"ml":400}` || a.Changes[0].Seq != 4 {
		t.Fatalf("phone A: %+v; want B's edit of w1 at seq 4", a.Changes)
	}
}

// When a full page ends, own rows after it are left out on the next call
// and the cursor still ends at the newest row.
func TestSyncCursorMovesPastOwnRecordsWhenPaging(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken
	// Seq 1 from phone B, seqs 2 to 4 from phone A, seq 5 from phone B.
	s.sync(token, map[string]any{"device_id": phoneB, "changes": []any{change("water_logs", "b1", 100, `{}`)}})
	s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{
		change("water_logs", "a1", 100, `{}`),
		change("water_logs", "a2", 100, `{}`),
		change("water_logs", "a3", 100, `{}`),
	}})
	s.sync(token, map[string]any{"device_id": phoneB, "changes": []any{change("water_logs", "b2", 100, `{}`)}})

	first := s.sync(token, map[string]any{"device_id": phoneA, "limit": 1})
	if got := ids(first.Changes); strings.Join(got, ",") != "b1" || first.Cursor != 1 || !first.More {
		t.Fatalf("first page: ids %v, cursor %d, more %v; want b1, 1, true", got, first.Cursor, first.More)
	}
	second := s.sync(token, map[string]any{"device_id": phoneA, "cursor": first.Cursor, "limit": 1})
	if got := ids(second.Changes); strings.Join(got, ",") != "b2" || second.Cursor != 5 || second.More {
		t.Fatalf("second page: ids %v, cursor %d, more %v; want b2, 5, false", got, second.Cursor, second.More)
	}
}

// limit 0 pushes without pulling; more still says whether changes wait.
func TestSyncPushOnly(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken

	res := s.sync(token, map[string]any{"device_id": phoneA, "cursor": 0, "limit": 0, "changes": []any{change("water_logs", "w1", 100, `{}`)}})
	if res.Accepted != 1 || len(res.Changes) != 0 || res.Cursor != 0 || res.More {
		t.Errorf("push only, nothing from others: %+v; want 1 accepted, cursor 0, no more", res)
	}

	s.sync(token, map[string]any{"device_id": phoneB, "changes": []any{change("water_logs", "w2", 100, `{}`)}})
	res = s.sync(token, map[string]any{"device_id": phoneA, "cursor": 0, "limit": 0})
	if len(res.Changes) != 0 || res.Cursor != 0 || !res.More {
		t.Errorf("push only, B's row waiting: %+v; want no changes, cursor 0, more", res)
	}
}

// A cursor past the newest seq (a database restored from a backup, or an
// app that kept a deleted account's cursor) comes back as the newest seq,
// so the device still receives the writes that follow.
func TestSyncCursorAheadOfServer(t *testing.T) {
	tests := []struct {
		name  string
		limit int
	}{
		{"pull", 500},
		{"push only", 0},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			s := newServer(t)
			token := s.register("raj@example.com").AccessToken
			s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{
				change("water_logs", "w1", 100, `{}`),
				change("water_logs", "w2", 100, `{}`),
			}})

			b := s.sync(token, map[string]any{"device_id": phoneB, "cursor": 1000, "limit": tt.limit})
			if len(b.Changes) != 0 || b.Cursor != 2 || b.More {
				t.Fatalf("cursor 1000 with 2 writes: %+v; want no changes, cursor 2, no more", b)
			}

			s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{change("water_logs", "w3", 100, `{}`)}})
			b = s.sync(token, map[string]any{"device_id": phoneB, "cursor": b.Cursor})
			if got := ids(b.Changes); strings.Join(got, ",") != "w3" || b.Cursor != 3 {
				t.Fatalf("the next write: ids %v, cursor %d; want w3 and 3", got, b.Cursor)
			}
		})
	}
}

func TestSyncValidation(t *testing.T) {
	// body returns a sync request from phone A with the given changes.
	body := func(changes ...any) map[string]any {
		return map[string]any{"device_id": phoneA, "changes": changes}
	}
	withData := func(data string) map[string]any { return change("water_logs", "w1", 100, data) }
	many := func(n int) []any {
		changes := make([]any, n)
		for i := range changes {
			changes[i] = change("water_logs", fmt.Sprint(i), 100, `{}`)
		}
		return changes
	}

	tests := []struct {
		name string
		body any
		code string // expected error code; empty means the request is fine
	}{
		{"no device id", map[string]any{}, "invalid_device_id"},
		{"device id not a UUID", map[string]any{"device_id": "my-phone"}, "invalid_device_id"},
		{"negative cursor", map[string]any{"device_id": phoneA, "cursor": -1}, "invalid_cursor"},
		{"negative limit", map[string]any{"device_id": phoneA, "limit": -1}, "invalid_limit"},
		{"limit 1001", map[string]any{"device_id": phoneA, "limit": 1001}, "invalid_limit"},
		{"limit 1000", map[string]any{"device_id": phoneA, "limit": 1000}, ""},
		{"500 changes", body(many(500)...), ""},
		{"501 changes", body(many(501)...), "too_many_changes"},

		{"table empty", body(change("", "w1", 100, `{}`)), "invalid_change"},
		{"table with capitals", body(change("Water_logs", "w1", 100, `{}`)), "invalid_change"},
		{"table starting with a digit", body(change("1water", "w1", 100, `{}`)), "invalid_change"},
		{"table with a dash", body(change("water-logs", "w1", 100, `{}`)), "invalid_change"},
		{"table with a space", body(change("water logs", "w1", 100, `{}`)), "invalid_change"},
		{"table of 65 characters", body(change("t"+strings.Repeat("a", 64), "w1", 100, `{}`)), "invalid_change"},
		{"table of 64 characters", body(change("t"+strings.Repeat("a", 63), "w1", 100, `{}`)), ""},
		{"table of one letter", body(change("t", "w1", 100, `{}`)), ""},

		{"id empty", body(change("water_logs", "", 100, `{}`)), "invalid_change"},
		{"id of 129 characters", body(change("water_logs", strings.Repeat("i", 129), 100, `{}`)), "invalid_change"},
		{"id of 128 characters", body(change("water_logs", strings.Repeat("i", 128), 100, `{}`)), ""},
		{"id of 128 two-byte characters", body(change("water_logs", strings.Repeat("é", 128), 100, `{}`)), ""},
		{"id with a NUL", body(change("water_logs", "w\x001", 100, `{}`)), "invalid_change"},

		{"updated_at missing", body(map[string]any{"table": "water_logs", "id": "w1", "data": json.RawMessage(`{}`)}), "invalid_change"},
		{"updated_at negative", body(change("water_logs", "w1", -1, `{}`)), "invalid_change"},
		{"updated_at in milliseconds", body(change("water_logs", "w1", 1766455200000, `{}`)), "invalid_change"},
		{"updated_at of 11 digits", body(change("water_logs", "w1", 10_000_000_000, `{}`)), "invalid_change"},
		{"updated_at of 1", body(change("water_logs", "w1", 1, `{}`)), ""},
		{"updated_at of 10 digits", body(change("water_logs", "w1", 9_999_999_999, `{}`)), ""},

		{"data missing", body(map[string]any{"table": "water_logs", "id": "w1", "updated_at": 100}), "invalid_change"},
		{"data null", body(withData(`null`)), "invalid_change"},
		{"data an array", body(withData(`[1,2]`)), "invalid_change"},
		{"data a string", body(withData(`"text"`)), "invalid_change"},
		{"data a number", body(withData(`42`)), "invalid_change"},
		{"data an empty object", body(withData(`{}`)), ""},
		{"data over 1 MB", body(withData(`{"t":"` + strings.Repeat("x", 1<<20) + `"}`)), "invalid_change"},
		{"data of exactly 1 MB", body(withData(`{"t":"` + strings.Repeat("x", 1<<20-8) + `"}`)), ""},
		{"data with bytes that are not UTF-8", `{"device_id":"` + phoneA + `","changes":[{"table":"t","id":"1","updated_at":1,"data":{"x":"` + "\xff\xfe" + `"}}]}`, "invalid_change"},
		{"a bad change among good ones", body(change("water_logs", "ok", 100, `{}`), change("BAD", "w1", 100, `{}`)), "invalid_change"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			s := newServer(t)
			token := s.register("raj@example.com").AccessToken
			rec := s.post("/v1/sync", token, tt.body)
			if tt.code == "" {
				expectStatus(t, rec, http.StatusOK)
				return
			}
			expectError(t, rec, http.StatusBadRequest, tt.code)
			// A refused request changes nothing, not even its good changes.
			if n := decode[meView](t, s.get("/v1/me", token)).Records; n != 0 {
				t.Errorf("a refused request stored %d records", n)
			}
		})
	}
}

func TestSyncMalformedBodies(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken
	tests := []struct {
		name string
		body string
	}{
		{"empty", ""},
		{"not JSON", "device_id=" + phoneA},
		{"cursor as text", `{"device_id":"` + phoneA + `","cursor":"5"}`},
		{"updated_at with a fraction", `{"device_id":"` + phoneA + `","changes":[{"table":"t","id":"1","updated_at":1.5,"data":{}}]}`},
		{"changes not a list", `{"device_id":"` + phoneA + `","changes":{}}`},
		{"a change that is a number", `{"device_id":"` + phoneA + `","changes":[0]}`},
		{"trailing data", `{"device_id":"` + phoneA + `"} x`},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			expectError(t, s.post("/v1/sync", token, tt.body), http.StatusBadRequest, "invalid_json")
		})
	}
}

// A body of hundreds of thousands of tiny elements is refused with the
// error that says why, and without storing anything. (How little memory
// that takes is tested in the syncer package.)
func TestSyncHugeListOfTinyChanges(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken
	list := func(element string, n int) string {
		return `{"device_id":"` + phoneA + `","changes":[` + strings.TrimSuffix(strings.Repeat(element+",", n), ",") + `]}`
	}

	// 600,000 empty objects: 1.8 MB, under the body limit.
	expectError(t, s.post("/v1/sync", token, list(`{}`, 600_000)), http.StatusBadRequest, "too_many_changes")
	// 900,000 zeros: the first zero ends the decoding.
	expectError(t, s.post("/v1/sync", token, list(`0`, 900_000)), http.StatusBadRequest, "invalid_json")

	if n := decode[meView](t, s.get("/v1/me", token)).Records; n != 0 {
		t.Errorf("a refused body stored %d records", n)
	}
}

// The whole body may be at most 2 MB, even when each row is within its
// own 1 MB limit, and the largest request the app sends fits.
func TestSyncBodySize(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken
	rows := func(n int) map[string]any {
		changes := make([]any, n)
		for i := range changes {
			changes[i] = change("notes", fmt.Sprint(i), 100, `{"text":"`+strings.Repeat("x", 1_000_000)+`"}`)
		}
		return map[string]any{"device_id": phoneA, "changes": changes}
	}

	rec := s.post("/v1/sync", token, rows(3))
	expectError(t, rec, http.StatusRequestEntityTooLarge, "body_too_large")
	if msg := decode[errorResponse](t, rec).Error.Message; !strings.Contains(msg, "2 MB") {
		t.Errorf("message %q does not name the 2 MB limit", msg)
	}
	if n := decode[meView](t, s.get("/v1/me", token)).Records; n != 0 {
		t.Errorf("a refused body stored %d records", n)
	}

	res := s.sync(token, rows(2)) // about 2,000,000 bytes: under 2 MB (2,097,152)
	if res.Accepted != 2 {
		t.Errorf("accepted %d of 2 rows", res.Accepted)
	}

	// One row of the server's own limit, 1 MB, fits too.
	big := change("notes", "big", 100, `{"t":"`+strings.Repeat("x", syncer.MaxDataBytes-8)+`"}`)
	if res := s.sync(token, map[string]any{"device_id": phoneA, "changes": []any{big}}); res.Accepted != 1 {
		t.Errorf("a 1 MB row: accepted %d", res.Accepted)
	}
}

// The app pushes batches of at most 200 rows or 1,500,000 bytes, counting
// each row's JSON plus 120 bytes. Its fullest batch must fit in the body
// limit, even with long ids (the app allows up to 128 characters).
func TestSyncBodyFitsTheAppsLargestBatch(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken

	// 200 rows whose JSON is 7,380 bytes each: 200 × (7,380 + 120) is
	// exactly the app's 1,500,000 bytes. Data that is mostly escapes (\")
	// or 4-byte characters would only make the body smaller, because the
	// app counts the bytes of its own encoding.
	const rows, rowBytes = 200, 1_500_000/200 - 120
	changes := make([]any, rows)
	for i := range changes {
		id := fmt.Sprintf("%0128d", i)
		data := `{"key":"` + id + `","t":"`
		data += strings.Repeat("x", rowBytes-len(data)-2) + `"}`
		changes[i] = change("custom_habit_entries", id, 100, data)
	}
	body, err := json.Marshal(map[string]any{"device_id": phoneA, "cursor": 123456789, "limit": 0, "changes": changes})
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("body of %d bytes", len(body))
	if res := s.sync(token, string(body)); res.Accepted != rows {
		t.Errorf("accepted %d of %d rows", res.Accepted, rows)
	}
}

// ids lists the ids of pulled changes, in order.
func ids(changes []syncer.PulledChange) []string {
	out := []string{}
	for _, c := range changes {
		out = append(out, c.ID)
	}
	return out
}

// Rows come back as they were sent: <, > and & are not turned into
// six-byte escapes such as \u003c, which would make a page bigger than its
// byte budget. JSON readers see the same text either way.
func TestSyncAnswerIsNotHTMLEscaped(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken
	// Sent as text: json.Marshal in the test helpers would escape it already.
	s.sync(token, `{"device_id":"`+phoneA+`","changes":[{"table":"notes","id":"n1","updated_at":100,"data":{"text":"<b>Tea & toast</b>"}}]}`)

	rec := s.post("/v1/sync", token, map[string]any{"device_id": phoneB})
	expectStatus(t, rec, http.StatusOK)
	if body := rec.Body.String(); !strings.Contains(body, `{"text":"<b>Tea & toast</b>"}`) {
		t.Errorf("the row was escaped in the answer: %s", body)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/json; charset=utf-8" {
		t.Errorf("Content-Type = %q", ct)
	}
}

// pageBudget is the syncer's maxPullBytes: the most one page of pulled
// changes may hold, unless its single row is larger.
const pageBudget = 2 << 20

// U+2028 and U+2029 are valid in JSON text, and Dart's jsonEncode leaves
// them as they are, three bytes each. Go's encoder writes them as six-byte
// escapes such as \u2028, in the sync answer and the export alike, so the
// server must count them at six bytes. Otherwise rows full of them would
// make a page twice its budget, and an export twice the account's size.
func TestSyncPageWithLineSeparatorsStaysInBudget(t *testing.T) {
	s := newServer(t)
	token := s.register("raj@example.com").AccessToken

	// Three rows of 200,000 line separators: 600,008 bytes each as sent,
	// 1,200,008 as the answer writes them. Counted as sent, all three
	// would fit in one 2 MB page, 3.6 MB of answer.
	data := `{"t":"` + strings.Repeat("\u2028", 200_000) + `"}`
	var rows []string
	var counted int64
	for i := range 3 {
		id := fmt.Sprintf("n%d", i)
		rows = append(rows, `{"table":"notes","id":"`+id+`","updated_at":100,"data":`+data+`}`)
		counted += store.SizeOf("notes", id, []byte(data))
	}
	// Sent as text: json.Marshal in the test helpers would escape them
	// already.
	if res := s.sync(token, `{"device_id":"`+phoneA+`","limit":0,"changes":[`+strings.Join(rows, ",")+`]}`); res.Accepted != 3 {
		t.Fatalf("accepted %d of 3 rows", res.Accepted)
	}

	pulled, pages, cursor := 0, 0, int64(0)
	for {
		rec := s.post("/v1/sync", token, map[string]any{"device_id": phoneB, "cursor": cursor, "limit": 1000})
		expectStatus(t, rec, http.StatusOK)
		if n := rec.Body.Len(); n > pageBudget {
			t.Fatalf("page %d is %d bytes, over the budget of %d", pages+1, n, pageBudget)
		}
		page := decode[syncer.Result](t, rec)
		for _, ch := range page.Changes {
			// The raw JSON holds escapes now; the text it stands for is
			// the same.
			var row struct{ T string }
			if err := json.Unmarshal(ch.Data, &row); err != nil || row.T != strings.Repeat("\u2028", 200_000) {
				t.Fatalf("row %s came back changed (%v)", ch.ID, err)
			}
		}
		pulled += len(page.Changes)
		pages++
		cursor = page.Cursor
		if !page.More {
			break
		}
	}
	// Two such rows are 2.4 MB in the answer, so each page holds one.
	if pulled != 3 || pages != 3 {
		t.Errorf("pulled %d rows in %d pages, want 3 in 3", pulled, pages)
	}

	// The export is never bigger than what the account counts against its
	// storage limit, which is what its deadline is worked out from.
	rec := s.get("/v1/export", token)
	expectStatus(t, rec, http.StatusOK)
	if n := int64(rec.Body.Len()); n > counted {
		t.Errorf("the export is %d bytes, more than the %d the account counts", n, counted)
	}
}
