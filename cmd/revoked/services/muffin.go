package services

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"time"

	"revoked/util"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/types"
)

const (
	muffinApp       = "revoked"
	muffinTimeout   = 10 * time.Second
	muffinMaxAnswer = 4 << 10
	// muffinCodeTTL is how long Muffin keeps a code. Until then "not
	// connected" may only mean that it was not entered yet.
	muffinCodeTTL = 10 * time.Minute
)

// MuffinCode connects an account once it is entered in Muffin.
type MuffinCode struct {
	Code      string    `json:"code"`
	ExpiresAt time.Time `json:"expires_at"`
	// Link opens Muffin with the code filled in.
	Link string `json:"-"`
}

type muffinAccount struct {
	Ref     string `json:"ref"`
	Name    string `json:"name,omitempty"`
	Version string `json:"version,omitempty"`
}

var muffinClient = &http.Client{
	Timeout: muffinTimeout,
	// A redirect would carry an address somewhere the operator never named.
	CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
}

// SignMuffin proves that a message comes from this server, and when.
func SignMuffin(secret string, body []byte, at time.Time) string {
	t := strconv.FormatInt(at.Unix(), 10)
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(t + "."))
	mac.Write(body)
	return "t=" + t + ",v1=" + hex.EncodeToString(mac.Sum(nil))
}

func postMuffin(ctx context.Context, s util.MuffinSettings, action string, account muffinAccount, out any) error {
	body, err := json.Marshal(map[string]any{"v": 1, "app": muffinApp, "action": action, "account": account})
	if err != nil {
		return fmt.Errorf("muffin: encode: %w", err)
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.URL, bytes.NewReader(body))
	if err != nil {
		return fmt.Errorf("muffin: request: %w", err)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Muffin-Signature", SignMuffin(s.Secret, body, time.Now()))
	res, err := muffinClient.Do(req)
	if err != nil {
		return fmt.Errorf("muffin: %w", err)
	}
	defer func() { _ = res.Body.Close() }()
	if res.StatusCode != http.StatusOK {
		return fmt.Errorf("muffin: status %d", res.StatusCode)
	}
	if err := json.NewDecoder(io.LimitReader(res.Body, muffinMaxAnswer)).Decode(out); err != nil {
		return fmt.Errorf("muffin: answer: %w", err)
	}
	return nil
}

func muffinAccountOf(user *core.Record) muffinAccount {
	return muffinAccount{Ref: user.Id, Name: user.Email(), Version: util.Version()}
}

// NewMuffinCode asks Muffin for a code for user. This is the first time Muffin
// hears of the account.
func NewMuffinCode(ctx context.Context, app core.App, s util.MuffinSettings, user *core.Record) (MuffinCode, error) {
	// First, so that an account Muffin knows of is always marked.
	if err := markMuffin(app, user.Id, types.NowDateTime()); err != nil {
		return MuffinCode{}, err
	}
	var out MuffinCode
	if err := postMuffin(ctx, s, "code", muffinAccountOf(user), &out); err != nil {
		return MuffinCode{}, err
	}
	if out.Code == "" {
		return MuffinCode{}, fmt.Errorf("muffin: answer without a code")
	}
	out.Link = s.AppURL + "/#/apps/" + muffinApp + "/verbinden?code=" + url.QueryEscape(out.Code)
	return out, nil
}

// TellMuffin sends the address and version of an account that asked for a code
// before, and reports whether it is connected. One that is not any more is
// forgotten.
func TellMuffin(ctx context.Context, app core.App, s util.MuffinSettings, user *core.Record) (bool, error) {
	asked := user.GetDateTime(util.Fields.User.MuffinAskedAt)
	if asked.IsZero() {
		return false, nil
	}
	var out struct {
		Connected bool `json:"connected"`
	}
	if err := postMuffin(ctx, s, "update", muffinAccountOf(user), &out); err != nil {
		return false, err
	}
	if !out.Connected && time.Since(asked.Time()) > muffinCodeTTL {
		return false, markMuffin(app, user.Id, types.DateTime{})
	}
	return out.Connected, nil
}

// LeaveMuffin ends the connection of an account.
func LeaveMuffin(ctx context.Context, app core.App, s util.MuffinSettings, userID string) error {
	if err := postMuffin(ctx, s, "remove", muffinAccount{Ref: userID}, &struct{}{}); err != nil {
		return err
	}
	return markMuffin(app, userID, types.DateTime{})
}

// markMuffin writes the one column directly: this is bookkeeping, not a change
// to the account that anybody should be told about.
func markMuffin(app core.App, userID string, at types.DateTime) error {
	_, err := app.DB().Update(util.Coll.Users,
		dbx.Params{util.Fields.User.MuffinAskedAt: at.String()}, dbx.HashExp{"id": userID}).Execute()
	return err
}
