package main

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestRouting(t *testing.T) {
	p := profile("trojan://demo@example.org:443")
	for _, strategy := range []string{"AsIs", "IPIfNonMatch", "IPOnDemand"} {
		r := Routing{Proxy: "tiktok.com", Direct: "10.0.0.0/8, example.org", Block: "ads.example.org", Strategy: strategy, Separate: true, Local: "https://dns.google/dns-query", Remote: "1.1.1.1"}
		b, err := configure(p.Config, Options{Route: &r, Idle: 300, Stats: true, Sniff: true, LAN: true, Password: "sample"})
		if err != nil {
			t.Fatal(err)
		}
		if err = validate(string(b)); err != nil {
			t.Fatal(err)
		}
		var m M
		json.Unmarshal(b, &m)
		rules := m["routing"].(M)["rules"].([]any)
		if rules[len(rules)-1].(M)["outboundTag"] != "hb-direct" || !strings.Contains(string(b), "domain:tiktok.com") {
			t.Fatal("route settings ignored")
		}
	}
}
