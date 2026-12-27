package main

/*
#include <stdlib.h>
*/
import "C"
import "encoding/json"
import "golang.org/x/sys/unix"

//export HelloBPNDescriptor
func HelloBPNDescriptor() C.int {
	var control unix.CtlInfo
	copy(control.Name[:], "com.apple.net.utun_control")
	var limit unix.Rlimit
	if unix.Getrlimit(unix.RLIMIT_NOFILE, &limit) != nil {
		return -1
	}
	found := -1
	for fd := 3; fd < int(min(limit.Cur, 65536)); fd++ {
		peer, err := unix.Getpeername(fd)
		addr, ok := peer.(*unix.SockaddrCtl)
		if err != nil || !ok {
			continue
		}
		if control.Id == 0 && unix.IoctlCtlInfo(fd, &control) != nil {
			continue
		}
		if addr.ID == control.Id {
			if found >= 0 {
				return -1
			}
			found = fd
		}
	}
	return C.int(found)
}

//export HelloBPNParse
func HelloBPNParse(s *C.char) *C.char {
	b, _ := json.Marshal(parse(C.GoString(s)))
	return C.CString(string(b))
}

//export HelloBPNStart
func HelloBPNStart(fd C.int, s *C.char) (rc C.int) {
	defer func() {
		if recover() != nil {
			rc = 4
		}
	}()
	return C.int(start(int(fd), C.GoString(s)))
}

//export HelloBPNStop
func HelloBPNStop() { stop() }
