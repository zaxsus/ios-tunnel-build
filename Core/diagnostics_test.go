package main

import (
	"fmt"
	"github.com/xtls/xray-core/common/log"
	"net"
	"strings"
	"testing"
)

func TestDiagnostics(t *testing.T) {
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	config := `{"outbounds":[{"protocol":"%s","settings":{"address":"127.0.0.1","port":%d}}]}`
	if probe(fmt.Sprintf(config, "vless", ln.Addr().(*net.TCPAddr).Port)) < 1 || probe(fmt.Sprintf(config, "hysteria", 443)) != -3 {
		t.Fatal("probe")
	}
	var j journal
	for i := 0; i < 60; i++ {
		j.Handle(&log.GeneralMessage{Content: "token=test https://example.org/private"})
	}
	if len(j.lines) != 48 || strings.Contains(j.snapshot(), "private") || strings.Contains(j.snapshot(), "test") {
		t.Fatal("journal")
	}
}
