package tests

import (
	"net/http"
	"strings"
	"testing"

	"revoked/cmd/revoked/routes"
	"revoked/tests/testutils"
	"revoked/util"

	"github.com/golang-jwt/jwt/v5"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/security"
)

// webVaultFixture is an account with a workspace, its app session and a web
// session.
type webVaultFixture struct {
	t             *testing.T
	baseURL       string
	app           *pocketbase.PocketBase
	api           *testutils.PBClient
	device        *testutils.PasskeyDevice
	user, ws      string
	appToken, web string
}

func newWebVaultFixture(t *testing.T) *webVaultFixture {
	t.Helper()
	baseURL, app := testutils.SetupTestApp(t)
	return webVaultFixtureFor(t, baseURL, app)
}

func webVaultFixtureFor(t *testing.T, baseURL string, app *pocketbase.PocketBase) *webVaultFixture {
	t.Helper()
	api := testutils.NewPBClient(t, baseURL)
	user, token, device, err := testutils.CreateRandomUserWithDevice(baseURL)
	if err != nil {
		t.Fatalf("user: %v", err)
	}
	session, err := device.SignInWeb()
	if err != nil {
		t.Fatalf("web sign-in: %v", err)
	}
	return &webVaultFixture{t: t, baseURL: baseURL, app: app, api: api, device: device, user: user,
		ws: activeWorkspaceOf(t, api, user, token), appToken: token, web: session.Token}
}

func (f *webVaultFixture) record(key, value string, extra map[string]any) string {
	f.t.Helper()
	body := map[string]any{
		util.Fields.Record.Key: key, util.Fields.Record.Value: value, util.Fields.Record.Label: "Label " + key,
		util.Fields.Record.Type: util.TypeText, util.Fields.Record.Format: util.FormatDefault,
		util.Fields.Record.User: f.user, util.Fields.Record.Workspace: f.ws,
	}
	for k, v := range extra {
		body[k] = v
	}
	return extractID(f.t, f.baseURL, util.Coll.Records, f.appToken, body)
}

// list returns the entries by id, and the raw answer.
func (f *webVaultFixture) list() (map[string]map[string]any, string) {
	f.t.Helper()
	res := f.api.E.GET("/api/web/vault").WithHeader("Authorization", f.web).Expect().Status(http.StatusOK)
	res.Header("Cache-Control").IsEqual("no-store")
	out := map[string]map[string]any{}
	for _, v := range res.JSON().Object().Value("records").Array().Iter() {
		m := v.Object().Raw()
		out[m["id"].(string)] = m
	}
	return out, res.Body().Raw()
}

func (f *webVaultFixture) open(token, id, what, approval string) (int, string) {
	f.t.Helper()
	res := f.api.E.POST("/api/web/vault/"+id+"/"+what).WithHeader("Authorization", token).
		WithJSON(map[string]any{"approval": approval}).Expect()
	return res.Raw().StatusCode, res.Body().Raw()
}

// A web session is good for the web vault and nothing else. Whoever takes one
// from a browser cannot turn it into an account of their own: no other route
// accepts it, it does not renew itself, and it adds no passkey.
func TestWebSessionReachesOnlyTheWebVault(t *testing.T) {
	f := newWebVaultFixture(t)
	id := f.record("city", "Köln", nil)

	refused := []struct{ method, path string }{
		{"GET", "/api/collections/records/records"},
		{"GET", "/api/collections/records/records/" + id},
		{"PATCH", "/api/collections/records/records/" + id},
		{"DELETE", "/api/collections/records/records/" + id},
		{"GET", "/api/collections/users/records/" + f.user},
		{"POST", "/api/collections/users/auth-refresh"},
		{"POST", "/api/collections/apiKeys/records"},
		{"POST", "/api/files/token"},
		{"POST", "/api/batch"},
		{"POST", "/api/passkeys/tickets"},
		{"GET", "/api/2fa"},
		{"POST", "/oidc/authorize/app"},
		{"POST", "/oidc/authorize/consent"},
		{"GET", "/api/webhooks"},
	}
	for _, scheme := range []string{"", "Bearer ", "bearer "} {
		for _, r := range refused {
			res := f.api.E.Request(r.method, r.path).WithHeader("Authorization", scheme+f.web).
				WithRedirectPolicy(0).Expect()
			if status := res.Raw().StatusCode; status < 300 {
				t.Errorf("%s %s with %q answered a web session with %d", r.method, r.path, scheme, status)
			}
		}
	}
	f.api.E.GET("/api/collections/records/records").WithHeader("Authorization", f.web).
		Expect().Status(http.StatusForbidden).JSON().Object().Value("code").String().
		IsEqual(util.Errors.WebSessionLimited.ErrorCode)

	// A passkey approval made with it opens hidden entries, and approves no
	// service.
	for _, purpose := range []string{routes.ApprovalPurposeSignIn, routes.ApprovalPurposeConnect} {
		if _, err := f.device.Approve(f.web, purpose, "ticket"); err == nil {
			t.Errorf("a web session began an approval for %s", purpose)
		}
	}
	f.api.Get(util.Coll.Records, id, f.appToken).Expect().Status(http.StatusOK)
}

func TestWebSessionTokenIsChecked(t *testing.T) {
	f := newWebVaultFixture(t)
	get := func(token string) int {
		return f.api.E.GET("/api/web/vault").WithHeader("Authorization", token).Expect().Raw().StatusCode
	}
	if got := get(f.web); got != http.StatusOK {
		t.Fatalf("a good web session got %d", got)
	}
	f.api.E.GET("/api/web/vault").Expect().Status(http.StatusUnauthorized)
	if got := get(f.web[:len(f.web)-3] + "abc"); got != http.StatusUnauthorized {
		t.Errorf("a changed signature got %d", got)
	}

	user, err := f.app.FindRecordById(util.Coll.Users, f.user)
	if err != nil {
		t.Fatal(err)
	}
	claims, err := security.ParseUnverifiedJWT(f.web)
	if err != nil {
		t.Fatal(err)
	}
	// An app session relabelled with its own key is not a web session.
	forged, err := security.NewJWT(jwt.MapClaims{core.TokenClaimType: claims[core.TokenClaimType],
		core.TokenClaimId: user.Id, core.TokenClaimCollectionId: user.Collection().Id},
		user.TokenKey()+user.Collection().AuthToken.Secret, util.WebSessionTTL)
	if err != nil {
		t.Fatal(err)
	}
	if got := get(forged); got != http.StatusUnauthorized {
		t.Errorf("a token signed with the app session's key got %d", got)
	}
	// Ends with the session, not with the token lifetime of the app.
	exp, err := claims.GetExpirationTime()
	if err != nil || exp == nil {
		t.Fatalf("no expiry: %v", err)
	}
	if left := exp.Unix() - jwt.NewNumericDate(user.GetDateTime("updated").Time()).Unix(); left > int64(util.WebSessionTTL.Seconds())+120 {
		t.Errorf("the web session lasts %d seconds", left)
	}

	// Ending every session ends this one.
	user.RefreshTokenKey()
	if err := f.app.Save(user); err != nil {
		t.Fatal(err)
	}
	if got := get(f.web); got != http.StatusUnauthorized {
		t.Errorf("a web session outlived the account's sessions: %d", got)
	}
}

// What is hidden or encrypted is not in the list at all, rather than sent and
// masked by the page.
func TestWebVaultListLeavesOutWhatIsHidden(t *testing.T) {
	f := newWebVaultFixture(t)
	r := util.Fields.Record
	plain := f.record("city", "plain-canary", nil)
	hidden := f.record("pin", "hidden-canary", map[string]any{r.Format: util.FormatHidden})
	alias := f.record("pin_alias", "", map[string]any{r.AliasOf: hidden})
	sealed := f.record("tax", "sealed-canary", nil)
	if _, err := f.app.DB().Update(util.Coll.Records, dbx.Params{r.Sealed: true},
		dbx.HashExp{"id": sealed}).Execute(); err != nil {
		t.Fatal(err)
	}
	file := uploadFileRecord(f.api, f.appToken, fileRecordFields(f.user, f.ws, "cv"), "cv.pdf", testutils.MinimalPDF(1)).
		Status(http.StatusOK).JSON().Object().Value("id").String().Raw()
	hiddenFields := fileRecordFields(f.user, f.ws, "contract")
	hiddenFields[r.Format] = util.FormatHidden
	hiddenFile := uploadFileRecord(f.api, f.appToken, hiddenFields, "name-canary.pdf", testutils.MinimalPDF(1)).
		Status(http.StatusOK).JSON().Object().Value("id").String().Raw()
	section := extractID(t, f.baseURL, util.Coll.Sections, f.appToken, map[string]any{
		util.Fields.Section.Key: "home", util.Fields.Section.Name: "Home", util.Fields.Section.Records: []string{plain},
		util.Fields.Section.User: f.user, util.Fields.Section.Workspace: f.ws,
	})

	other := webVaultFixtureFor(t, f.baseURL, f.app)
	foreign := other.record("city", "foreign-canary", nil)

	rows, raw := f.list()
	for id, state := range map[string]string{plain: "open", hidden: "hidden", alias: "hidden", sealed: "encrypted", file: "open", hiddenFile: "hidden"} {
		if rows[id] == nil || rows[id]["state"] != state {
			t.Errorf("entry %v should be %s", rows[id], state)
		}
	}
	if rows[plain]["value"] != "plain-canary" || rows[file]["filename"] != "cv.pdf" {
		t.Errorf("open entries are incomplete: %v %v", rows[plain], rows[file])
	}
	if rows[foreign] != nil {
		t.Error("someone else's entry is listed")
	}
	for _, canary := range []string{"hidden-canary", "sealed-canary", "name-canary", "foreign-canary"} {
		if strings.Contains(raw, canary) {
			t.Errorf("the list carries %s", canary)
		}
	}
	if !strings.Contains(raw, section) {
		t.Error("the section is missing")
	}

	// Opening them.
	if status, body := f.open(f.web, plain, "value", ""); status != http.StatusOK || !strings.Contains(body, "plain-canary") {
		t.Errorf("an open entry: %d %s", status, body)
	}
	for _, c := range []struct {
		id, what string
		status   int
	}{
		{hidden, "value", http.StatusForbidden},
		{alias, "value", http.StatusForbidden},
		{hiddenFile, "file", http.StatusForbidden},
		{sealed, "value", http.StatusBadRequest},
		{foreign, "value", http.StatusNotFound},
		{file, "value", http.StatusNotFound},
		{plain, "file", http.StatusNotFound},
	} {
		if status, body := f.open(f.web, c.id, c.what, ""); status != c.status || strings.Contains(body, "canary") {
			t.Errorf("%s of %s without an approval: %d %s", c.what, c.id, status, body)
		}
	}
	res := f.api.E.POST("/api/web/vault/"+file+"/file").WithHeader("Authorization", f.web).Expect().Status(http.StatusOK)
	res.Header("Content-Disposition").Contains("cv.pdf")
	res.Header("X-Content-Type-Options").IsEqual("nosniff")
	if res.Body().Raw() != string(testutils.MinimalPDF(1)) {
		t.Error("the file arrived changed")
	}
}

// One approval shows one hidden entry, once.
func TestWebVaultRevealTakesAnApprovalForThatEntry(t *testing.T) {
	f := newWebVaultFixture(t)
	hide := map[string]any{util.Fields.Record.Format: util.FormatHidden}
	pin := f.record("pin", "pin-canary", hide)
	puk := f.record("puk", "puk-canary", hide)

	approve := func(d *testutils.PasskeyDevice, token, purpose, ticket string) string {
		t.Helper()
		approval, err := d.Approve(token, purpose, ticket)
		if err != nil {
			t.Fatalf("approve: %v", err)
		}
		return approval
	}

	approval := approve(f.device, f.web, routes.ApprovalPurposeReveal, pin)
	if status, body := f.open(f.web, pin, "value", approval); status != http.StatusOK || !strings.Contains(body, "pin-canary") {
		t.Fatalf("approved reveal: %d %s", status, body)
	}
	if status, _ := f.open(f.web, pin, "value", approval); status != http.StatusForbidden {
		t.Errorf("an approval worked twice: %d", status)
	}
	if status, _ := f.open(f.web, puk, "value", approve(f.device, f.web, routes.ApprovalPurposeReveal, pin)); status != http.StatusForbidden {
		t.Errorf("an approval for one entry opened another: %d", status)
	}
	if status, _ := f.open(f.web, pin, "value", approve(f.device, f.appToken, routes.ApprovalPurposeSignIn, pin)); status != http.StatusForbidden {
		t.Errorf("an approval for a sign-in opened an entry: %d", status)
	}
	other := webVaultFixtureFor(t, f.baseURL, f.app)
	if status, _ := f.open(f.web, pin, "value", approve(other.device, other.web, routes.ApprovalPurposeReveal, pin)); status != http.StatusForbidden {
		t.Errorf("someone else's approval opened an entry: %d", status)
	}
}

// Someone who left the workspace reads nothing there any more, though their
// entries and their active workspace may still say otherwise.
func TestWebVaultNeedsMembership(t *testing.T) {
	f := newWebVaultFixture(t)
	id := f.record("city", "left-canary", nil)
	if _, err := f.app.DB().Delete(util.Coll.WorkspaceMembers, dbx.HashExp{
		util.Fields.WorkspaceMember.User: f.user, util.Fields.WorkspaceMember.Workspace: f.ws}).Execute(); err != nil {
		t.Fatal(err)
	}
	f.api.E.GET("/api/web/vault").WithHeader("Authorization", f.web).Expect().Status(http.StatusForbidden)
	if status, _ := f.open(f.web, id, "value", ""); status != http.StatusNotFound {
		t.Errorf("a former member read an entry: %d", status)
	}
}

// An account made on the page is signed in to an empty vault.
func TestWebVaultOfANewAccountIsEmpty(t *testing.T) {
	baseURL, _ := testutils.SetupTestApp(t)
	api := testutils.NewPBClient(t, baseURL)
	device := testutils.NewPasskeyDevice(baseURL)
	if _, err := device.Register(map[string]any{"email": "web-vault-new@example.com"}); err != nil {
		t.Fatalf("register: %v", err)
	}
	session, err := device.SignInWeb()
	if err != nil {
		t.Fatalf("web sign-in: %v", err)
	}
	out := api.E.GET("/api/web/vault").WithHeader("Authorization", session.Token).Expect().Status(http.StatusOK).JSON().Object()
	out.Value("records").Array().IsEmpty()
	out.Value("sections").Array().IsEmpty()
}

// The authenticator app is asked for as well, and what follows is still a web
// session. An unknown kind of session is refused, not answered with the app's.
func TestWebSessionAfterTwoFactor(t *testing.T) {
	f := newWebVaultFixture(t)
	fakeTotpClock(t)
	secret, _ := enableTotp(t, f.api.E, f.appToken)

	code, verifier := passkeyCode(t, f.device)
	f.api.E.POST("/api/passkeys/token").WithJSON(map[string]any{"code": code, "verifier": verifier, "session": "wide"}).
		Expect().Status(http.StatusBadRequest)

	code, verifier = passkeyCode(t, f.device)
	challenge := f.api.E.POST("/api/passkeys/token").
		WithJSON(map[string]any{"code": code, "verifier": verifier, "session": "web"}).
		Expect().Status(http.StatusUnauthorized).JSON().Object().Value("challenge").String().Raw()
	token := f.api.E.POST("/api/passkeys/token/2fa").
		WithJSON(map[string]any{"challenge": challenge, "code": totpNow(t, secret)}).
		Expect().Status(http.StatusOK).JSON().Object().Value("token").String().Raw()
	f.api.E.GET("/api/web/vault").WithHeader("Authorization", token).Expect().Status(http.StatusOK)
	f.api.E.GET("/api/2fa").WithHeader("Authorization", token).Expect().Status(http.StatusForbidden)
}

// A new value takes the passkey, for that entry, once. It reaches whoever reads
// the entry through an alias too.
func TestWebVaultChange(t *testing.T) {
	f := newWebVaultFixture(t)
	r := util.Fields.Record
	hours := f.record("opening_hours", "Mo 9-18", nil)
	alias := f.record("hours_alias", "", map[string]any{r.AliasOf: hours})
	other := f.record("city", "Berlin", nil)
	sealed := f.record("tax", "sealed", nil)
	if _, err := f.app.DB().Update(util.Coll.Records, dbx.Params{r.Sealed: true}, dbx.HashExp{"id": sealed}).Execute(); err != nil {
		t.Fatal(err)
	}
	file := uploadFileRecord(f.api, f.appToken, fileRecordFields(f.user, f.ws, "cv"), "cv.pdf", testutils.MinimalPDF(1)).
		Status(http.StatusOK).JSON().Object().Value("id").String().Raw()
	stranger := webVaultFixtureFor(t, f.baseURL, f.app)

	approve := func(d *testutils.PasskeyDevice, token, purpose, id string) string {
		t.Helper()
		approval, err := d.Approve(token, purpose, id)
		if err != nil {
			t.Fatalf("approve: %v", err)
		}
		return approval
	}
	change := func(token, id, approval, value string) int {
		return f.api.E.POST("/api/web/vault/"+id+"/change").WithHeader("Authorization", token).
			WithJSON(map[string]any{"approval": approval, "value": value}).Expect().Raw().StatusCode
	}
	value := func(id string) any {
		rows, _ := f.list()
		return rows[id]["value"]
	}

	for name, approval := range map[string]string{
		"none":          "",
		"to reveal":     approve(f.device, f.web, routes.ApprovalPurposeReveal, hours),
		"another entry": approve(f.device, f.web, routes.ApprovalPurposeChange, other),
		"someone else":  approve(stranger.device, stranger.web, routes.ApprovalPurposeChange, hours),
	} {
		if status := change(f.web, hours, approval, "x"); status != http.StatusForbidden {
			t.Errorf("approval %q: %d", name, status)
		}
	}
	if status := change(stranger.web, hours, approve(stranger.device, stranger.web, routes.ApprovalPurposeChange, hours), "x"); status != http.StatusNotFound {
		t.Errorf("someone else's entry: %d", status)
	}
	if value(hours) != "Mo 9-18" {
		t.Fatal("a refused change was saved")
	}

	good := approve(f.device, f.web, routes.ApprovalPurposeChange, hours)
	if status := change(f.web, hours, good, "Mo 10-19"); status != http.StatusOK || value(hours) != "Mo 10-19" || value(alias) != "Mo 10-19" {
		t.Fatalf("change: %d %v %v", status, value(hours), value(alias))
	}
	if status := change(f.web, hours, good, "x"); status != http.StatusForbidden {
		t.Errorf("an approval changed twice: %d", status)
	}
	if status := change(f.web, alias, approve(f.device, f.web, routes.ApprovalPurposeChange, alias), "Mo 8-20"); status != http.StatusOK || value(hours) != "Mo 8-20" {
		t.Errorf("through the alias: %d %v", status, value(hours))
	}
	if status := change(f.web, hours, approve(f.device, f.web, routes.ApprovalPurposeChange, hours), ""); status != http.StatusBadRequest {
		t.Errorf("an empty value: %d", status)
	}
	if status := change(f.web, sealed, approve(f.device, f.web, routes.ApprovalPurposeChange, sealed), "x"); status != http.StatusBadRequest {
		t.Errorf("an encrypted entry: %d", status)
	}
	if status := change(f.web, file, approve(f.device, f.web, routes.ApprovalPurposeChange, file), "x"); status != http.StatusNotFound {
		t.Errorf("a file: %d", status)
	}
}
