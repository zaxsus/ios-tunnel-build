package main

/*
#include <stdlib.h>
*/
import "C"
import "encoding/json"
import "golang.org/x/sys/unix"
import "os"
import "runtime/debug"
import "strconv"
import "path/filepath"

//export HelloBPNLogs
func HelloBPNLogs() *C.char { return C.CString(records.snapshot()) }

//export HelloBPNProbe
func HelloBPNProbe(s *C.char) C.int { return C.int(probe(C.GoString(s))) }

//export HelloBPNStats
func HelloBPNStats() *C.char {
	b, _ := json.Marshal(counters())
	return C.CString(string(b))
}

//export HelloBPNPrepare
func HelloBPNPrepare(path, profile *C.char) (rc C.int) {
	defer func() {
		if recover() != nil {
			rc = 1
		}
	}()
	var r Routing
	if json.Unmarshal([]byte(C.GoString(profile)), &r) != nil || prepareAssets(C.GoString(path), r) != nil {
		return 1
	}
	return 0
}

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

//export HelloBPNHidden
func HelloBPNHidden(name, config *C.char) C.int {
	if hiddenHost(C.GoString(name), C.GoString(config)) {
		return 1
	}
	return 0
}

//export HelloBPNParse
func HelloBPNParse(s *C.char) *C.char {
	b, _ := json.Marshal(parse(C.GoString(s)))
	return C.CString(string(b))
}

//export HelloBPNStart
func HelloBPNStart(fd C.int, s, options *C.char) (rc C.int) {
	defer func() {
		if recover() != nil {
			rc = 4
		}
	}()
	var o Options
	if json.Unmarshal([]byte(C.GoString(options)), &o) != nil {
		return 4
	}
	if o.Assets != "" {
		os.Setenv("xray.location.asset", filepath.Join(o.Assets, "active"))
	}
	os.Setenv("HELLOBPN_TCP_MAX", strconv.Itoa(o.TCP))
	config, err := configure(C.GoString(s), o)
	if err != nil {
		return 5
	}
	result := start(int(fd), string(config))
	if o.Memory >= 16 && o.Memory <= 48 {
		debug.SetMemoryLimit(int64(o.Memory) << 20)
	}
	return C.int(result)
}

//export HelloBPNStop
func HelloBPNStop() { stop() }
