package util

import (
	"errors"
	"net"
	"net/url"
	"os"
	"strings"
)

// Lets a person connect their account in the Muffin portal
// (docs/installation/muffin.md). Off unless all three are set.
const (
	MuffinURLEnv    = "MUFFIN_URL"
	MuffinSecretEnv = "MUFFIN_SECRET"
	MuffinAppURLEnv = "MUFFIN_APP_URL"
)

// MuffinSettings says where Muffin takes messages, what they are signed with
// and where people open it.
type MuffinSettings struct{ URL, Secret, AppURL string }

// Muffin returns the settings, and whether the feature is on. The error says
// what is wrong with settings that were meant to turn it on.
func Muffin() (MuffinSettings, bool, error) {
	s := MuffinSettings{
		URL:    strings.TrimSpace(os.Getenv(MuffinURLEnv)),
		Secret: strings.TrimSpace(os.Getenv(MuffinSecretEnv)),
		AppURL: strings.TrimRight(strings.TrimSpace(os.Getenv(MuffinAppURLEnv)), "/"),
	}
	if s == (MuffinSettings{}) {
		return s, false, nil
	}
	if !muffinAddress(s.URL) || !muffinAddress(s.AppURL) {
		return s, false, errors.New(MuffinURLEnv + " and " + MuffinAppURLEnv + " must be https addresses (http only for localhost)")
	}
	if len(s.Secret) < 32 {
		return s, false, errors.New(MuffinSecretEnv + " must have at least 32 characters")
	}
	return s, true, nil
}

func muffinAddress(raw string) bool {
	u, err := url.Parse(raw)
	if err != nil || u.Host == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" {
		return false
	}
	ip := net.ParseIP(u.Hostname())
	local := u.Hostname() == "localhost" || (ip != nil && ip.IsLoopback())
	return u.Scheme == "https" || (u.Scheme == "http" && local)
}
