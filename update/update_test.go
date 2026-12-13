package main

import (
	"archive/zip"
	"bytes"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func sign(t *testing.T, ver string, b []byte, target string) []byte {
	t.Helper()
	pub, key, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	prev := publicKey
	t.Cleanup(func() { publicKey = prev })
	publicKey = base64.RawURLEncoding.EncodeToString(pub)
	sha := sha256.Sum256(b)
	payload, _ := json.Marshal(manifest{repo, ver, map[string]asset{target: {hex.EncodeToString(sha[:]), int64(len(b))}}})
	data, _ := json.Marshal(map[string][]byte{"payload": payload, "signature": ed25519.Sign(key, payload)})
	return data
}
func mock(metadata, archive []byte, count *int) func(string, time.Duration) (io.ReadCloser, error) {
	return func(url string, d time.Duration) (io.ReadCloser, error) {
		if url == releases+"latest/download/BlankSound-updates.json" {
			return io.NopCloser(bytes.NewReader(metadata)), nil
		}
		*count++
		return io.NopCloser(bytes.NewReader(archive)), nil
	}
}
func TestFeed(t *testing.T) {
	if number("0.10") <= number("0.9.9") || number("0.1.0") != number("0.1") || number("0.1-rc1") != -1 {
		t.Fatal("version ordering")
	}
	dir := t.TempDir()
	blob := []byte("signed archive")
	n := 0
	for _, ver := range []string{"0.0", version} {
		info := sign(t, ver, blob, platform)
		if msg, err := check(mock(info, blob, &n), dir); err != nil || msg != "current" || n != 0 {
			t.Fatal("unexpected downgrade")
		}
	}
	info := sign(t, "9.0", blob, platform)
	if _, err := verify(info, publicKey, "invalid-target"); err == nil {
		t.Fatal("wrong platform")
	}
	invalid := bytes.Clone(info)
	invalid[len(invalid)-6] ^= 1
	if _, err := check(mock(invalid, blob, &n), dir); err == nil || n != 0 {
		t.Fatal("bad signature accepted")
	}
	if _, err := check(mock(info, []byte("wrong archive!"), &n), dir); err == nil {
		t.Fatal("wrong hash accepted")
	}
	for range 2 {
		if msg, err := check(mock(info, blob, &n), dir); err != nil || msg != "ready 9.0" {
			t.Fatal(msg, err)
		}
	}
	if n != 2 {
		t.Fatal("cached package should be reused")
	}
	if _, err := prepare(dir, t.TempDir(), "8.0"); err == nil {
		t.Fatal("wrong update")
	}
	os.WriteFile(filepath.Join(dir, "archive"), []byte("corrupt"), 0600)
	if _, err := prepare(dir, t.TempDir(), "9.0"); err == nil {
		t.Fatal("corrupt cache")
	}
}
func TestArchivePaths(t *testing.T) {
	for _, name := range []string{"../outside", "/tmp/outside", "dir/../outside", "bad\\name", "valid/file"} {
		var b bytes.Buffer
		z := zip.NewWriter(&b)
		f, _ := z.Create(name)
		io.WriteString(f, "test")
		z.Close()
		err := unpack(t.TempDir(), "windows-x64", b.Bytes())
		if (err == nil) != (name == "valid/file") {
			t.Fatal(name, err)
		}
	}
}
func TestRollback(t *testing.T) {
	for _, success := range []bool{false, true} {
		dir := t.TempDir()
		root := filepath.Join(dir, "app")
		fresh := filepath.Join(dir, "new")
		backup := filepath.Join(dir, "old")
		for _, p := range []string{root, fresh} {
			os.Mkdir(p, 0700)
			os.WriteFile(filepath.Join(p, "id"), []byte(p), 0600)
		}
		err := swap(root, fresh, backup, func(string) error {
			if success {
				return nil
			}
			return bad
		})
		data, _ := os.ReadFile(filepath.Join(root, "id"))
		if (err == nil) != success || strings.HasSuffix(string(data), "new") != success {
			t.Fatal(err, string(data))
		}
	}
}

// On a release Mac, use the production public key and all published archive formats.
func TestBuiltRelease(t *testing.T) {
	dir := os.Getenv("BLANKSOUND_RELEASE_DIR")
	if dir == "" {
		t.Skip("set BLANKSOUND_RELEASE_DIR to validate signed archives")
	}
	data, err := os.ReadFile(filepath.Join(dir, "BlankSound-updates.json"))
	if err != nil {
		t.Fatal(err)
	}
	prevPlatform, prevVersion := platform, version
	defer func() { platform = prevPlatform; version = prevVersion }()
	version = "0.0"
	for _, platform = range []string{"macos-arm64", "windows-x64", "linux-x64"} {
		m, err := verify(data, publicKey, platform)
		if err != nil || m.Version != prevVersion {
			t.Fatal(platform, err)
		}
		cache := t.TempDir()
		if err = os.Link(filepath.Join(dir, m.filename()), filepath.Join(cache, "archive")); err != nil {
			t.Fatal(err)
		}
		if err = os.WriteFile(filepath.Join(cache, "manifest"), data, 0600); err != nil {
			t.Fatal(err)
		}
		if _, err = prepare(cache, t.TempDir(), m.Version); err != nil {
			t.Fatal(platform, err)
		}
		t.Log(platform, "signature, hash, unpack and layout OK")
	}
}
