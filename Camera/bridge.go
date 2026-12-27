//go:build ios

package main

import "C"
import (
	"sync"
	"unsafe"
)

// Stable numeric IDs keep a cancelled sequence from touching a new connection.
var registry = struct {
	sync.Mutex
	id      int
	current *session
}{}

func find(id C.int) *session {
	registry.Lock()
	defer registry.Unlock()
	if registry.id == int(id) {
		return registry.current
	}
	return nil
}

//export PawOpen
func PawOpen(host, user, pass, pin *C.char) C.int {
	registry.Lock()
	defer registry.Unlock()
	if registry.current != nil {
		registry.current.cancel()
	}
	s := newSession()
	registry.id++
	registry.current = s
	go s.connect(C.GoString(host), C.GoString(user), C.GoString(pass), C.GoString(pin))
	return C.int(registry.id)
}

//export PawClose
func PawClose(id C.int) {
	registry.Lock()
	defer registry.Unlock()
	if registry.id == int(id) && registry.current != nil {
		registry.current.cancel()
		registry.current = nil
	}
}

//export PawFrame
func PawFrame(id C.int, dst *unsafe.Pointer) C.int {
	s := find(id)
	if s == nil {
		return -9
	}
	buf, status := s.take()
	if status < 0 {
		return C.int(status)
	}
	if len(buf) > 0 {
		*dst = C.CBytes(buf)
	}
	return C.int(len(buf))
}

//export PawKey
func PawKey(id, key C.int) C.int {
	if s := find(id); s != nil && s.send(int(key)) {
		return 1
	}
	return 0
}
