package main

import (
	"encoding/base64"
	"strings"
	"testing"
)

func TestLinks(t *testing.T) {
	id := "11111111-2222-4333-8444-555555555555"
	v := "vless://" + id + "@example.org:443?"
	enc := base64.StdEncoding.EncodeToString
	lines := []string{v + "security=reality&sni=example.com&pbk=ZWFzeXRlc3RrZXkxMjM0NTY3ODkwMTIzNDU2Nzg5MDE&sid=abcd&flow=xtls-rprx-vision", v + "security=tls&type=ws&path=%2Fa", v + "type=xhttp&security=tls", v + "type=grpc&security=tls&serviceName=test", "vmess://" + enc([]byte(`{"add":"example.org","port":443,"id":"`+id+`","tls":"tls","net":"ws"}`)), "hy2://secret@example.org:443", "hy2://secret@example.org:443?obfs=salamander&obfs-password=test", "trojan://secret@example.org:443", "ss://" + enc([]byte("aes-128-gcm:secret")) + "@example.org:443", `{"outbounds":[{"protocol":"freedom"}]}`}
	for _, s := range lines {
		if profile(s).Config == "" {
			t.Error(s)
		}
	}
	r := parse(enc([]byte(strings.Join(lines, "\n") + "\nbad")))
	if len(r.Items) != len(lines) || r.Skipped != 1 {
		t.Error("subscription", len(r.Items), r.Skipped)
	}
	for _, s := range []string{"{}", "hy2://p@example.org?obfs=salamander", "vless://", "bad", "hysteria://test@example.org:443"} {
		if profile(s).Config != "" {
			t.Error("accepted invalid")
		}
	}
}
func TestLegacy(t *testing.T) {
	p := profile(`{"outbounds":[{"protocol":"vless","streamSettings":{"security":"tls","tlsSettings":{"serverName":"example.org"}},"settings":{"vnext":[{"address":"example.org","port":443,"users":[{"id":"11111111-2222-4333-8444-555555555555","encryption":"none"}]}]}}]}`)
	if p.Config == "" || strings.Contains(p.Config, "vnext") {
		t.Fatal("legacy JSON conversion failed")
	}
}
