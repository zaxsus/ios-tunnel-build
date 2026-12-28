package main

import (
	"github.com/xtls/xray-core/common/log"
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
	records.Lock()
	records.lines = nil
	records.Unlock()
	x, err := core.StartInstance("json", []byte(config))
	if err != nil {
		records.Handle(&log.GeneralMessage{Severity: log.Severity_Error, Content: err})
		return 3
	}
	engine = x
	return 0
}
func counters() [2]int64 {
	mu.Lock()
	defer mu.Unlock()
	var values [2]int64
	if engine != nil {
		for i, direction := range []string{"uplink", "downlink"} {
			if counter := engine.Stats.GetCounter("inbound>>>tun>>>traffic>>>" + direction); counter != nil {
				values[i] = counter.Value()
			}
		}
	}
	return values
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
