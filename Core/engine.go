package main

import (
	"github.com/xtls/xray-core/core"
	"os"
	"runtime/debug"
	"strconv"
	"sync"
)

var engine *core.Instance
var mu sync.Mutex

func start(fd int, config string) int {
	mu.Lock()
	defer mu.Unlock()
	if engine != nil || fd < 3 {
		return 1
	}
	debug.SetMemoryLimit(28 << 20)
	if os.Setenv("xray.tun.fd", strconv.Itoa(fd)) != nil {
		return 2
	}
	x, err := core.StartInstance("json", []byte(config))
	if err != nil {
		return 3
	}
	engine = x
	return 0
}
func stop() {
	mu.Lock()
	defer mu.Unlock()
	if engine != nil {
		engine.Close()
		engine = nil
	}
}
func main() {}
