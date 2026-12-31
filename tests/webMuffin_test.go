package tests

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"revoked/cmd/revoked/services"
	"revoked/util"

	"github.com/pocketbase/dbx"
)

const muffinSecret = "a-shared-secret-of-32-characters"

// fakeMuffin is the other side of docs/installation/muffin.md.
type fakeMuffin struct {
	mu        sync.Mutex
	connected map[string]string
	got       []string
	down      bool
}

func newFakeMuffin(t *testing.T) *fakeMuffin {
	t.Helper()
	f := &fakeMuffin{connected: map[string]string{}}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		f.mu.Lock()
		defer f.mu.Unlock()
		raw, _ := io.ReadAll(r.Body)
		header := r.Header.Get("X-Muffin-Signature")
		at, _, _ := strings.Cut(strings.TrimPrefix(header, "t="), ",")
		sec, _ := strconv.ParseInt(at, 10, 64)
		if services.SignMuffin(muffinSecret, raw, time.Unix(sec, 0)) != header {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		if f.down {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		var m struct {
			App, Action string
			Account     struct{ Ref, Name string }
		}
		_ = json.Unmarshal(raw, &m)
		f.got = append(f.got, m.App+" "+m.Action+" "+m.Account.Name)
		_, known := f.connected[m.Account.Ref]
		switch m.Action {
		case "code":
			_, _ = io.WriteString(w, `{"code":"MK47TQ","expires_at":"2099-01-01T00:00:00Z"}`)
			return
		case "update":
			if known {
				f.connected[m.Account.Ref] = m.Account.Name
			}
		case "remove":
			delete(f.connected, m.Account.Ref)
			known = false
		}
		_ = json.NewEncoder(w).Encode(map[string]bool{"connected": known})
	}))
	t.Cleanup(srv.Close)
	t.Setenv(util.MuffinURLEnv, srv.URL)
	t.Setenv(util.MuffinSecretEnv, muffinSecret)
	t.Setenv(util.MuffinAppURLEnv, "https://muffin.example")
	return f
}

func (f *fakeMuffin) with(do func()) {
	f.mu.Lock()
	defer f.mu.Unlock()
	do()
}

// name waits until Muffin knows the account under want; "" is not at all.
func (f *fakeMuffin) waitFor(t *testing.T, ref, want string) {
	t.Helper()
	for deadline := time.Now().Add(5 * time.Second); time.Now().Before(deadline); time.Sleep(10 * time.Millisecond) {
		got := ""
		f.with(func() { got = f.connected[ref] })
		if got == want {
			return
		}
	}
	t.Fatalf("Muffin never heard of %q", want)
}

func (f *webVaultFixture) muffin(method string) (int, map[string]any) {
	f.t.Helper()
	res := f.api.E.Request(method, "/api/web/muffin").WithHeader("Authorization", f.web).Expect()
	out := map[string]any{}
	_ = json.Unmarshal([]byte(res.Body().Raw()), &out)
	return res.Raw().StatusCode, out
}

// The same example stands in docs/installation/muffin.md.
func TestMuffinSignature(t *testing.T) {
	got := services.SignMuffin("secret", []byte(`{"v":1}`), time.Unix(1798700000, 0))
	if want := "t=1798700000,v1=ab2fc9451cbca8250b1d65849a14b91c1bd8ca97fac47ebcb137a3226116fc0c"; got != want {
		t.Errorf("got %s", got)
	}
}

func TestMuffinIsOffByDefault(t *testing.T) {
	f := newWebVaultFixture(t)
	f.api.E.GET("/muffin").WithHeader("Accept", browserAccept).Expect().Status(http.StatusNotFound)
	if status, out := f.muffin("POST"); status != http.StatusNotFound || out["code"] != util.Errors.MuffinDisabled.ErrorCode {
		t.Errorf("code: %d %v", status, out)
	}
	for _, c := range []struct{ url, secret, app string }{
		{"http://muffin.example/link", muffinSecret, "https://muffin.example"},
		{"https://muffin.example/link", "short", "https://muffin.example"},
		{"https://muffin.example/link", muffinSecret, ""},
	} {
		t.Setenv(util.MuffinURLEnv, c.url)
		t.Setenv(util.MuffinSecretEnv, c.secret)
		t.Setenv(util.MuffinAppURLEnv, c.app)
		if _, on, err := util.Muffin(); on || err == nil {
			t.Errorf("%+v: on %v, %v", c, on, err)
		}
	}
}

func TestMuffinConnection(t *testing.T) {
	m := newFakeMuffin(t)
	f := newWebVaultFixture(t)
	page := f.api.E.GET("/muffin").WithHeader("Accept", browserAccept).Expect().Status(http.StatusOK).Body().Raw()
	for _, forbidden := range []string{"sessionStorage", "document.cookie", "indexedDB"} {
		if strings.Contains(page, forbidden) {
			t.Errorf("the page uses %s", forbidden)
		}
	}
	f.api.E.POST("/api/web/muffin").Expect().Status(http.StatusUnauthorized)

	// Nobody who has not asked is mentioned to Muffin.
	if status, out := f.muffin("GET"); status != http.StatusOK || out["connected"] != false {
		t.Fatalf("state: %d %v", status, out)
	}
	m.with(func() {
		if len(m.got) != 0 {
			t.Errorf("sent %v", m.got)
		}
	})

	user, err := f.app.FindRecordById(util.Coll.Users, f.user)
	if err != nil {
		t.Fatal(err)
	}
	status, out := f.muffin("POST")
	if status != http.StatusOK || out["code"] != "MK47TQ" || out["link"] != "https://muffin.example/#/apps/revoked/verbinden?code=MK47TQ" {
		t.Fatalf("code: %d %v", status, out)
	}
	m.with(func() {
		if len(m.got) != 1 || m.got[0] != "revoked code "+user.Email() {
			t.Errorf("sent %v", m.got)
		}
		m.connected[f.user] = user.Email()
	})
	if _, out := f.muffin("GET"); out["connected"] != true {
		t.Errorf("state: %v", out)
	}
	// The mark is nobody's business.
	if raw := f.api.Get(util.Coll.Users, f.user, f.appToken).Expect().Status(http.StatusOK).Body().Raw(); strings.Contains(raw, util.Fields.User.MuffinAskedAt) {
		t.Error("the account shows when it asked for a code")
	}

	// A new address arrives without anybody asking.
	user, _ = f.app.FindRecordById(util.Coll.Users, f.user)
	user.SetEmail("new-" + user.Email())
	if err := f.app.Save(user); err != nil {
		t.Fatal(err)
	}
	m.waitFor(t, f.user, user.Email())

	// It also ended every session.
	session, err := f.device.SignInWeb()
	if err != nil {
		t.Fatal(err)
	}
	f.web = session.Token

	m.with(func() { m.down = true })
	if status, out := f.muffin("DELETE"); status != http.StatusBadGateway || out["code"] != util.Errors.MuffinUnreachable.ErrorCode {
		t.Errorf("off while down: %d %v", status, out)
	}
	m.with(func() { m.down = false })
	if status, _ := f.muffin("DELETE"); status != http.StatusNoContent {
		t.Errorf("off: %d", status)
	}
	m.waitFor(t, f.user, "")
}

func TestClosingTheAccountLeavesMuffin(t *testing.T) {
	m := newFakeMuffin(t)
	f := newWebVaultFixture(t)
	f.muffin("POST")
	m.with(func() { m.connected[f.user] = "x" })
	if err := services.PurgeAccount(f.app, f.user); err != nil {
		t.Fatal(err)
	}
	m.waitFor(t, f.user, "")
}

// A code nobody entered is forgotten, but not before it has expired.
func TestMuffinForgetsAnUnusedCode(t *testing.T) {
	newFakeMuffin(t)
	f := newWebVaultFixture(t)
	f.muffin("POST")
	marked := func() bool {
		t.Helper()
		f.muffin("GET")
		user, err := f.app.FindRecordById(util.Coll.Users, f.user)
		if err != nil {
			t.Fatal(err)
		}
		return !user.GetDateTime(util.Fields.User.MuffinAskedAt).IsZero()
	}
	if !marked() {
		t.Error("forgotten too early")
	}
	if _, err := f.app.DB().Update(util.Coll.Users, dbx.Params{util.Fields.User.MuffinAskedAt: time.Now().Add(-11 * time.Minute).UTC().Format("2006-01-02 15:04:05.000Z")}, dbx.HashExp{"id": f.user}).Execute(); err != nil {
		t.Fatal(err)
	}
	if marked() {
		t.Error("an unused code is not forgotten")
	}
}
