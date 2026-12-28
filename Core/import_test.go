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

func TestAppMarker(t *testing.T) {
	raw := "trojan://secret@example.org:443"
	lines := []string{raw + "#%F0%9F%87%A9%F0%9F%87%AA%20Berlin", raw + "#Berlin%20%5Bno%20app%5D", raw + "?tag=NO_APP", raw + "#No%20Apple", raw + "?path=no-app"}
	r := parse(base64.StdEncoding.EncodeToString([]byte(strings.Join(lines, "\n"))))
	if len(r.Items) != 3 || r.Hidden != 2 || r.Items[0].Name != "🇩🇪 Berlin" {
		t.Fatalf("subscription: %d visible, %d hidden", len(r.Items), r.Hidden)
	}
	r = parse(`[{"tags":["test","no app"],"outbounds":[{"protocol":"freedom"}]},{"outbounds":[{"tag":"no-app","protocol":"freedom"}]},{"remarks":"🇯🇵 Tokyo","outbounds":[{"protocol":"freedom"}]}]`)
	if len(r.Items) != 1 || r.Hidden != 2 || r.Items[0].Name != "🇯🇵 Tokyo" {
		t.Fatalf("JSON: %d visible, %d hidden", len(r.Items), r.Hidden)
	}
	if !hiddenHost("🇩🇪 Berlin [NO APP]", "{}") || hiddenHost("Tokyo", `{"routing":{"tag":"no app"}}`) {
		t.Fatal("cached hosts")
	}
}

func TestRemnawaveDescription(t *testing.T) {
	enc := base64.StdEncoding.EncodeToString
	title := "🇩🇪 Berlin"
	description := "Для видео 🎬"
	base := "trojan://secret@example.org:443#%F0%9F%87%A9%F0%9F%87%AA%20Berlin"
	link := base + "?serverDescription=" + enc([]byte(description))
	batch := parse(enc([]byte(link)))
	if len(batch.Items) != 1 || batch.Items[0].Name != title || batch.Items[0].Description != description || batch.Items[0].Config != profile(base).Config {
		t.Fatal("description or name corrupted")
	}
	for _, v := range []string{"", "%zz", "!!"} {
		name, text := splitDescription(base + "?serverDescription=" + v)
		if name != base || text != "" {
			t.Fatal("bad metadata affected name")
		}
	}
	if _, v := splitDescription(base + "?serverDescription=8J+YgA=="); v != "😀" {
		t.Fatal("lost literal plus")
	}
	batch = parse(`[{"remarks":"🇩🇪 Berlin","meta":{"serverDescription":"Для видео 🎬"},"outbounds":[{"protocol":"freedom"}]}]`)
	if len(batch.Items) != 1 || batch.Items[0].Description != description || strings.Contains(batch.Items[0].Config, "serverDescription") {
		t.Fatal("JSON description")
	}
}
