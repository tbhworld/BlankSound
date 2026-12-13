//go:build darwin || linux

package main

import (
	"os/exec"
	"syscall"
	"time"
)

func hideConsole(c *exec.Cmd) {}
func waitForExit(pid int) bool {
	for i := 0; i < 300; i++ {
		if syscall.Kill(pid, 0) == syscall.ESRCH {
			return true
		}
		time.Sleep(100 * time.Millisecond)
	}
	return false
}
