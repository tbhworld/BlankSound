package main

import (
	"archive/tar"
	"archive/zip"
	"bufio"
	"bytes"
	"compress/gzip"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"
)

func layout() (folder, app, helper string) {
	switch platform {
	case "macos-arm64":
		return "BlankSound.app", "Contents/MacOS/BlankSound", "Contents/Helpers/BlankUpdate"
	case "windows-x64":
		return "BlankSound", "BlankSound.exe", "resources/app/bin/update.exe"
	default:
		return "BlankSound", "blanksound", "resources/app/bin/update"
	}
}

// Unpack only local, regular files from an authenticated archive in a fresh directory.
func unpack(stage, kind string, blob []byte) error {
	var total int64
	count := 0
	entry := func(name string, mode os.FileMode, size int64, r io.Reader) error {
		count++
		rel, err := filepath.Localize(strings.TrimSuffix(name, "/"))
		if err != nil || !filepath.IsLocal(rel) || strings.Contains(name, "\\") || count > 5000 || size < 0 || size > (1<<30)-total {
			return bad
		}
		total += size
		path := filepath.Join(stage, rel)
		if mode.IsDir() {
			return os.MkdirAll(path, 0755)
		}
		if !mode.IsRegular() {
			return bad
		}
		if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
			return err
		}
		perms := os.FileMode(0644)
		if mode&0111 != 0 {
			perms = 0755
		}
		f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, perms)
		if err != nil {
			return err
		}
		n, err := io.Copy(f, io.LimitReader(r, size+1))
		done := f.Close()
		if err != nil || n != size {
			return bad
		}
		return done
	}
	if kind == "linux-x64" {
		gz, err := gzip.NewReader(bytes.NewReader(blob))
		if err != nil {
			return err
		}
		defer gz.Close()
		t := tar.NewReader(gz)
		for {
			h, err := t.Next()
			if err == io.EOF {
				break
			}
			if err != nil {
				return err
			}
			if h.Typeflag != tar.TypeReg && h.Typeflag != tar.TypeDir {
				return bad
			}
			if err = entry(h.Name, h.FileInfo().Mode(), h.Size, t); err != nil {
				return err
			}
		}
	} else {
		z, err := zip.NewReader(bytes.NewReader(blob), int64(len(blob)))
		if err != nil {
			return err
		}
		for _, f := range z.File {
			r, err := f.Open()
			if err != nil {
				return err
			}
			err = entry(f.Name, f.Mode(), int64(f.UncompressedSize64), r)
			r.Close()
			if err != nil {
				return err
			}
		}
	}
	return nil
}
func validLayout(root string) bool {
	folder, app, helper := layout()
	if platform == "" || !filepath.IsAbs(root) || filepath.Base(root) != folder {
		return false
	}
	info, err := os.Lstat(root)
	if err != nil || !info.IsDir() {
		return false
	}
	for _, name := range []string{app, helper} {
		f, err := os.Lstat(filepath.Join(root, name))
		if err != nil || !f.Mode().IsRegular() || f.Size() == 0 {
			return false
		}
	}
	return true
}
func prepare(cache, stage, want string) (string, error) {
	data, err := readFile(filepath.Join(cache, "manifest"), maxManifest)
	if err != nil {
		return "", err
	}
	m, err := verify(data, publicKey, platform)
	if err != nil || m.Version != want || number(m.Version) <= number(version) {
		return "", bad
	}
	a := m.Assets[platform]
	b, err := readFile(filepath.Join(cache, "archive"), a.Size)
	if err != nil || !a.valid(b) {
		return "", bad
	}
	if err = unpack(stage, platform, b); err != nil {
		return "", err
	}
	folder, _, _ := layout()
	fresh := filepath.Join(stage, folder)
	if !validLayout(fresh) {
		return "", bad
	}
	if platform == "macos-arm64" && runtime.GOOS == "darwin" {
		if err = exec.Command("/usr/bin/codesign", "--verify", "--deep", "--strict", fresh).Run(); err != nil {
			return "", err
		}
	}
	return fresh, nil
}
func launch(root string) error {
	_, app, _ := layout()
	c := exec.Command(filepath.Join(root, app))
	if runtime.GOOS == "darwin" {
		c = exec.Command("/usr/bin/open", "-n", root)
	}
	c.Dir = filepath.Dir(root)
	return c.Start()
}

// Keep the previous application in a sibling backup. Never delete a user's install folder.
func swap(root, fresh, backup string, start func(string) error) error {
	if _, err := os.Lstat(backup); !os.IsNotExist(err) {
		return bad
	}
	var err error
	for n := 0; n < 40; n++ {
		if err = os.Rename(root, backup); err == nil {
			break
		}
		time.Sleep(250 * time.Millisecond)
	}
	if err != nil {
		_ = start(root)
		return err
	}
	if err = os.Rename(fresh, root); err == nil {
		if err = start(root); err == nil {
			return nil
		}
		if move := os.Rename(root, fresh); move != nil {
			return move
		}
	}
	if restore := os.Rename(backup, root); restore != nil {
		return restore
	}
	_ = start(root)
	return err
}

// Move the updater outside the target directory first so Windows can release all file handles.
func install(want string, pid int) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	_, _, helper := layout()
	root := self
	for range strings.Split(helper, "/") {
		root = filepath.Dir(root)
	}
	if !validLayout(root) || filepath.Join(root, helper) != self || pid <= 1 {
		return bad
	}
	stage, err := os.MkdirTemp(filepath.Dir(root), ".BlankSound-update-")
	if err != nil {
		return err
	}
	runner := filepath.Join(stage, filepath.Base(self))
	content, err := os.ReadFile(self)
	if err != nil {
		return err
	}
	if err = os.WriteFile(runner, content, 0700); err != nil {
		return err
	}
	c := exec.Command(runner, "finish", want, strconv.Itoa(pid))
	c.Dir = stage
	hideConsole(c)
	out, err := c.StdoutPipe()
	if err != nil {
		return err
	}
	if err = c.Start(); err != nil {
		return err
	}
	line, err := bufio.NewReader(out).ReadString('\n')
	if err != nil || strings.TrimSpace(line) != "installing" {
		_ = c.Wait()
		_ = os.RemoveAll(stage)
		return bad
	}
	_ = c.Process.Release()
	fmt.Println("installing")
	return nil
}

func finish(cache, want string, pid int) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	stage := filepath.Dir(self)
	if !strings.HasPrefix(filepath.Base(stage), ".BlankSound-update-") || pid <= 1 {
		return bad
	}
	folder, _, helper := layout()
	root := filepath.Join(filepath.Dir(stage), folder)
	if !validLayout(root) {
		return bad
	}
	// Never accept a target path from a release or a caller.
	installed, err := os.ReadFile(filepath.Join(root, helper))
	if err != nil {
		return err
	}
	me, err := os.ReadFile(self)
	if err != nil || !bytes.Equal(installed, me) {
		return bad
	}
	fresh, err := prepare(cache, stage, want)
	if err != nil {
		return err
	}
	backup := filepath.Join(stage, "previous")
	if _, err = fmt.Println("installing"); err != nil {
		return err
	}
	os.Stdout.Close()
	if !waitForExit(pid) {
		return errors.New("application is still running")
	}
	if err = swap(root, fresh, backup, launch); err != nil {
		return err
	}
	// Leave the previous build in the hidden staging folder for recovery.
	_ = os.Remove(self)
	return nil
}
func run() error {
	if len(os.Args) < 2 {
		return bad
	}
	dir, err := cacheDir()
	if err != nil {
		return err
	}
	switch os.Args[1] {
	case "check":
		result, err := check(get, dir)
		if err == nil {
			fmt.Println(result)
		}
		return err
	case "install", "finish":
		if len(os.Args) != 4 {
			return bad
		}
		pid, err := strconv.Atoi(os.Args[3])
		if err != nil || pid <= 1 {
			return bad
		}
		if os.Args[1] == "install" {
			return install(os.Args[2], pid)
		}
		return finish(dir, os.Args[2], pid)
	}
	return bad
}
func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
