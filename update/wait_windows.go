package main

import (
	"os/exec"
	"syscall"
)

func hideConsole(c *exec.Cmd) { c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true} }
func waitForExit(pid int) bool {
	h, err := syscall.OpenProcess(syscall.SYNCHRONIZE, false, uint32(pid))
	if err != nil {
		return err == syscall.Errno(87) // ERROR_INVALID_PARAMETER if the process already exited
	}
	defer syscall.CloseHandle(h)
	v, err := syscall.WaitForSingleObject(h, 30000)
	return err == nil && v == syscall.WAIT_OBJECT_0
}
