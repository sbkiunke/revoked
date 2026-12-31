package tests

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"revoked/cmd/revoked/services"
	"revoked/tests/testutils"
	"revoked/util"
)

// familyHost publishes a list of apps.
func familyHost(t *testing.T, serve http.HandlerFunc) string {
	t.Helper()
	srv := httptest.NewServer(serve)
	t.Cleanup(srv.Close)
	return strings.Replace(srv.URL, "127.0.0.1", "localhost", 1)
}

func listOf(members ...string) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/.well-known/revoked-family.json" {
			http.NotFound(w, r)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"version": 1, "members": members})
	}
}

func asking(family string) map[string]string {
	claims, _ := json.Marshal(map[string]any{"id_token": map[string]any{"revoked_family": map[string]any{"value": family}}})
	return map[string]string{"scope": "openid", "claims": string(claims)}
}

// familySignIn signs person in at s and returns the consent, the service's
// subject, the shared ID ("" for none) and the access token.
func familySignIn(t *testing.T, person *oidcPerson, s *oidcService, family string, agree bool) (consent map[string]any, sub, shared, access string) {
	t.Helper()
	consent, redirect := person.approve(t, s.params(asking(family)), map[string]any{"approve": true, "family": agree})
	resp, tokens := s.redeem(redirectParams(t, redirect).Get("code"))
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("token: %d %v", resp.StatusCode, tokens)
	}
	access = tokens["access_token"].(string)
	claims := verifyIDToken(t, s.baseURL, tokens["id_token"].(string))
	status, info := userinfo(t, s.baseURL, access)
	if status != http.StatusOK {
		t.Fatalf("userinfo: %d", status)
	}
	read := func(claim any) string {
		f, ok := claim.(map[string]any)
		if !ok {
			return ""
		}
		if f["id"] != family {
			t.Fatalf("family %v, want %s", f["id"], family)
		}
		return f["sub"].(string)
	}
	shared = read(claims["revoked_family"])
	if other := read(info["revoked_family"]); other != shared {
		t.Fatalf("userinfo says %q, the ID token %q", other, shared)
	}
	return consent, claims["sub"].(string), shared, access
}

func signInRow(t *testing.T, person *oidcPerson, clientID string) map[string]any {
	t.Helper()
	req, _ := http.NewRequest(http.MethodGet, person.baseURL+"/api/collections/signIns/records?perPage=100", nil)
	req.Header.Set("Authorization", person.token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	var out struct{ Items []map[string]any }
	_ = json.NewDecoder(resp.Body).Decode(&out)
	for _, row := range out.Items {
		if row["clientId"] == clientID {
			return row
		}
	}
	t.Fatalf("no row for %s", clientID)
	return nil
}

func TestSignInFamily(t *testing.T) {
	t.Setenv(util.AllowPrivateCallbacksEnv, "true")
	services.ForgetFamilies()
	baseURL, _ := testutils.SetupTestApp(t)
	munkki := newOIDCService(t, baseURL, "https://munkki.example")
	muffin := newOIDCService(t, baseURL, "https://muffin.example")
	stranger := newOIDCService(t, baseURL, "https://stranger.example")
	family := familyHost(t, listOf(munkki.clientID, muffin.clientID))
	second := familyHost(t, listOf(munkki.clientID))
	person := newOIDCPerson(t, baseURL)

	consent, plain, shared, _ := familySignIn(t, person, munkki, family, false)
	offer, _ := consent["family"].(map[string]any)
	if offer == nil || offer["origin"] != family || offer["shared"] != false || len(offer["members"].([]any)) != 2 {
		t.Fatalf("offer: %v", consent["family"])
	}
	if shared != "" {
		t.Fatal("shared without a yes")
	}

	_, sub, first, access := familySignIn(t, person, munkki, family, true)
	if first == "" || first == sub || sub != plain {
		t.Fatalf("sub %q (before %q), family %q", sub, plain, first)
	}
	_, muffinSub, same, _ := familySignIn(t, person, muffin, family, true)
	if same != first || muffinSub == sub {
		t.Fatalf("not the same person: %q %q", same, first)
	}
	if _, _, other, _ := familySignIn(t, newOIDCPerson(t, baseURL), muffin, family, true); other == first {
		t.Fatal("two people share an ID")
	}

	// The last choice stands on the screen, and a no takes effect.
	consent, _, _, _ = familySignIn(t, person, munkki, family, false)
	if consent["family"].(map[string]any)["shared"] != true {
		t.Fatal("the last choice is forgotten")
	}
	familySignIn(t, person, munkki, family, true)

	// Not on the list, and one family per service.
	if consent, _, got, _ := familySignIn(t, person, stranger, family, true); got != "" || consent["family"] != nil {
		t.Fatal("a stranger got in")
	}
	if consent, _, got, _ := familySignIn(t, person, munkki, second, true); got != "" || consent["family"] != nil {
		t.Fatal("a second family")
	}

	// New IDs for all: nothing is the same, and it can be shared again.
	row := signInRow(t, person, munkki.clientID)
	path := "/api/sign-ins/" + row["id"].(string) + "/disconnect"
	if status, _ := person.post(t, path, map[string]any{"family": true}); status != http.StatusBadRequest {
		t.Fatalf("family without newId: %d", status)
	}
	if status, out := person.post(t, path, map[string]any{"newId": true, "family": true}); status != http.StatusOK || out["newIdOnReturn"] != true {
		t.Fatalf("new IDs: %d %v", status, out)
	}
	if status, _ := userinfo(t, baseURL, access); status != http.StatusUnauthorized {
		t.Fatalf("an old token still reads: %d", status)
	}
	if signInRow(t, person, muffin.clientID)["status"] != "disconnected" {
		t.Fatal("the other app stays connected")
	}
	consent, newSub, renewed, _ := familySignIn(t, person, munkki, family, true)
	if consent["family"].(map[string]any)["shared"] != false {
		t.Fatal("ticked for a stranger")
	}
	_, newMuffin, renewedToo, _ := familySignIn(t, person, muffin, family, true)
	if newSub == sub || newMuffin == muffinSub || renewed == first || renewed == "" || renewedToo != renewed {
		t.Fatalf("not new: %q %q %q", newSub, renewed, renewedToo)
	}

	// A new ID for one app: never the shared one again, through any family.
	if status, _ := person.post(t, path, map[string]any{"newId": true}); status != http.StatusOK {
		t.Fatal(status)
	}
	for _, f := range []string{family, second} {
		if consent, _, got, _ := familySignIn(t, person, munkki, f, true); got != "" || consent["family"] != nil {
			t.Fatalf("recognised through %s", f)
		}
	}
	if _, _, still, _ := familySignIn(t, person, muffin, family, true); still != renewed {
		t.Fatal("the other app's ID changed")
	}
}

func TestSignInFamilyNeedsAGoodList(t *testing.T) {
	t.Setenv(util.AllowPrivateCallbacksEnv, "true")
	services.ForgetFamilies()
	baseURL, _ := testutils.SetupTestApp(t)
	app := newOIDCService(t, baseURL, "https://munkki.example")
	good := familyHost(t, listOf(app.clientID))
	many := make([]string, 21)
	for i := range many {
		many[i] = app.clientID
	}
	person := newOIDCPerson(t, baseURL)
	for name, family := range map[string]string{
		"missing":  familyHost(t, http.NotFound),
		"redirect": familyHost(t, func(w http.ResponseWriter, r *http.Request) { http.Redirect(w, r, good+r.URL.Path, http.StatusFound) }),
		"too large": familyHost(t, func(w http.ResponseWriter, r *http.Request) {
			listOf(app.clientID)(w, r)
			_, _ = w.Write([]byte(strings.Repeat(" ", 17<<10)))
		}),
		"too many":  familyHost(t, listOf(many...)),
		"wildcard":  familyHost(t, listOf(app.clientID, "https://*.example")),
		"no origin": "munkki",
	} {
		if consent, _, got, _ := familySignIn(t, person, app, family, true); got != "" || consent["family"] != nil {
			t.Errorf("%s: offered", name)
		}
	}
	t.Setenv(util.AllowPrivateCallbacksEnv, "")
	if consent, _, _, _ := familySignIn(t, person, app, good, true); consent["family"] != nil {
		t.Error("a private address was read")
	}
	if u, _ := url.Parse(good); u.Hostname() != "localhost" {
		t.Fatal(u)
	}
}
