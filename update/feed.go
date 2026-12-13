package main

import (
	"crypto/ed25519"
	"crypto/sha256"
	_ "embed"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"time"
)

//go:embed public.key
var publicKey string

//go:embed version.txt
var versionFile string

const repo = "tbhworld/BlankSound"
const releases = "https://github.com/" + repo + "/releases/"
const maxManifest = 16384
const maxArchive = 400 << 20

var version = strings.TrimSpace(versionFile)
var platform = map[string]string{"darwin/arm64": "macos-arm64", "linux/amd64": "linux-x64", "windows/amd64": "windows-x64"}[runtime.GOOS+"/"+runtime.GOARCH]
var bad = errors.New("invalid or untrusted BlankSound release")
var semver = regexp.MustCompile("^(0|[1-9][0-9]{0,5})[.](0|[1-9][0-9]{0,5})([.](0|[1-9][0-9]{0,5}))?$")

type asset struct {
	SHA256 string
	Size   int64
}
type manifest struct {
	App, Version string
	Assets       map[string]asset
}

func number(s string) int64 {
	if !semver.MatchString(s) {
		return -1
	}
	var v [3]int64
	for i, p := range strings.Split(s, ".") {
		v[i], _ = strconv.ParseInt(p, 10, 64)
	}
	return v[0]*1000000000000 + v[1]*1000000 + v[2]
}
func verify(data []byte, key string, target string) (manifest, error) {
	var envelope struct{ Payload, Signature []byte }
	var m manifest
	pk, err := base64.RawURLEncoding.DecodeString(strings.TrimSpace(key))
	if err != nil || len(pk) != ed25519.PublicKeySize || len(data) > maxManifest || json.Unmarshal(data, &envelope) != nil ||
		!ed25519.Verify(pk, envelope.Payload, envelope.Signature) || json.Unmarshal(envelope.Payload, &m) != nil ||
		m.App != repo || number(m.Version) < 0 || number(version) < 0 || target == "" {
		return manifest{}, bad
	}
	a := m.Assets[target]
	sum, err := hex.DecodeString(a.SHA256)
	if err != nil || len(sum) != 32 || a.Size <= 0 || a.Size > maxArchive {
		return manifest{}, bad
	}
	return m, nil
}
func (m manifest) filename() string {
	ext := ".zip"
	if platform == "linux-x64" {
		ext = ".tar.gz"
	}
	return "BlankSound-" + m.Version + "-" + platform + ext
}
func get(url string, timeout time.Duration) (io.ReadCloser, error) {
	c := &http.Client{Timeout: timeout, CheckRedirect: func(req *http.Request, via []*http.Request) error {
		h := req.URL.Hostname()
		if len(via) > 5 || req.URL.Scheme != "https" || req.URL.User != nil || req.URL.Port() != "" ||
			!(h == "github.com" || h == "release-assets.githubusercontent.com" || h == "objects.githubusercontent.com") {
			return bad
		}
		return nil
	}}
	req, err := http.NewRequest("GET", url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "BlankSound/"+version)
	r, err := c.Do(req)
	if err != nil {
		return nil, err
	}
	if r.StatusCode != 200 {
		r.Body.Close()
		return nil, fmt.Errorf("GitHub status %d", r.StatusCode)
	}
	return r.Body, nil
}
func readLimited(r io.Reader, n int64) ([]byte, error) {
	b, err := io.ReadAll(io.LimitReader(r, n+1))
	if err != nil || int64(len(b)) > n {
		return nil, bad
	}
	return b, nil
}
func readFile(path string, n int64) ([]byte, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	return readLimited(f, n)
}
func (a asset) valid(data []byte) bool {
	h := sha256.Sum256(data)
	return int64(len(data)) == a.Size && hex.EncodeToString(h[:]) == a.SHA256
}
func cacheDir() (string, error) {
	dir, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	dir = filepath.Join(dir, "BlankSound", "updates", platform)
	return dir, os.MkdirAll(dir, 0700)
}
func writeAtomic(dir, name string, b []byte) error {
	f, err := os.CreateTemp(dir, ".download-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(b)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), filepath.Join(dir, name))
}
func check(fetch func(string, time.Duration) (io.ReadCloser, error), dir string) (string, error) {
	resp, err := fetch(releases+"latest/download/BlankSound-updates.json", 25*time.Second)
	if err != nil {
		return "", err
	}
	data, err := readLimited(resp, maxManifest)
	resp.Close()
	if err != nil {
		return "", err
	}
	m, err := verify(data, publicKey, platform)
	if err != nil {
		return "", err
	}
	if number(m.Version) <= number(version) {
		return "current", nil
	}
	a := m.Assets[platform]
	cached, _ := readFile(filepath.Join(dir, "archive"), a.Size)
	if !a.valid(cached) {
		r, err := fetch(releases+"download/v"+m.Version+"/"+m.filename(), 15*time.Minute)
		if err != nil {
			return "", err
		}
		b, err := readLimited(r, a.Size)
		r.Close()
		if err != nil || !a.valid(b) {
			return "", bad
		}
		if err = writeAtomic(dir, "archive", b); err != nil {
			return "", err
		}
	}
	if err = writeAtomic(dir, "manifest", data); err != nil {
		return "", err
	}
	return "ready " + m.Version, nil
}
