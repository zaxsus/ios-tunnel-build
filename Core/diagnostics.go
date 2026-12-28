package main

import (
	"context"
	"encoding/json"
	"net"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	appLog "github.com/xtls/xray-core/app/log"
	"github.com/xtls/xray-core/common/log"
)

type journal struct {
	sync.Mutex
	lines []string
}

var records journal
var sensitive = regexp.MustCompile("(?i)[a-z]+://[^ ]+|[a-f0-9-]{32,}|(password|token|authorization)[=: ]+[^ ]+")

func (j *journal) Handle(m log.Message) {
	line := sensitive.ReplaceAllString(m.String(), "…")
	j.Lock()
	defer j.Unlock()
	if len(j.lines) >= 48 {
		j.lines = j.lines[1:]
	}
	j.lines = append(j.lines, time.Now().Format("15:04:05")+" "+line[:min(480, len(line))])
}
func (j *journal) snapshot() string {
	j.Lock()
	defer j.Unlock()
	return strings.Join(j.lines, "\n")
}
func init() {
	appLog.HandlerCreators[appLog.LogType_Console] = func(appLog.LogType, appLog.HandlerCreatorOptions) (log.Handler, error) { return &records, nil }
}

func probe(config string) int {
	var profile struct {
		Outbounds []struct {
			Protocol string
			Settings struct {
				Address string
				Port    uint16
			}
			StreamSettings struct{ Network string }
		}
	}
	if json.Unmarshal([]byte(config), &profile) != nil {
		return -2
	}
	for _, out := range profile.Outbounds {
		host := strings.Trim(out.Settings.Address, "[]")
		if host == "" || out.Settings.Port == 0 {
			continue
		}
		switch strings.ToLower(out.Protocol) {
		case "hysteria", "hysteria2", "wireguard", "tuic":
			return -3
		}
		switch strings.ToLower(out.StreamSettings.Network) {
		case "kcp", "mkcp", "quic", "hysteria":
			return -3
		}
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		ips, err := net.DefaultResolver.LookupIPAddr(ctx, host)
		if err != nil {
			return -1
		}
		var samples []int
		for _, ip := range ips {
			addr := net.JoinHostPort(ip.String(), strconv.Itoa(int(out.Settings.Port)))
			for i := 0; i < 3; i++ {
				d := net.Dialer{Timeout: 1500 * time.Millisecond}
				start := time.Now()
				conn, err := d.DialContext(ctx, "tcp", addr)
				if err != nil {
					break
				}
				elapsed := time.Since(start)
				conn.Close()
				samples = append(samples, max(1, int(elapsed.Round(time.Millisecond).Milliseconds())))
			}
			if len(samples) > 0 {
				sort.Ints(samples)
				return samples[len(samples)/2]
			}
		}
		return -1
	}
	return -2
}
