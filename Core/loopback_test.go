package main

import (
	"context"
	"encoding/json"
	"fmt"
	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/core"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// The two Xray instances and the destination only listen on loopback.
func TestLocalTransfer(t *testing.T) {
	dst := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { io.WriteString(w, "hellobpn-ok") }))
	defer dst.Close()
	for _, proto := range []string{"vless", "vmess"} {
		t.Run(proto, func(t *testing.T) {
			id := "11111111-2222-4333-8444-555555555555"
			l, err := net.Listen("tcp4", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			port := l.Addr().(*net.TCPAddr).Port
			l.Close()
			settings := M{"clients": []M{{"id": id}}}
			if proto == "vless" {
				settings["decryption"] = "none"
			}
			src, _ := json.Marshal(M{"log": M{"loglevel": "none"}, "inbounds": []M{{"listen": "127.0.0.1", "port": port, "protocol": proto, "settings": settings}}, "outbounds": []M{{"protocol": "freedom", "settings": M{"firewall": []M{{"action": "allow", "ip": []string{"127.0.0.1/32"}, "port": dst.Listener.Addr().(*net.TCPAddr).Port}, {"action": "block", "ip": []string{"0.0.0.0/0", "::/0"}}}}}}})
			server, err := core.StartInstance("json", src)
			if err != nil {
				t.Fatal(err)
			}
			defer server.Close()
			p := profile(fmt.Sprintf("%s://%s@127.0.0.1:%d?type=tcp", proto, id, port))
			var clientCfg M
			if err = json.Unmarshal([]byte(p.Config), &clientCfg); err != nil {
				t.Fatal(err)
			}
			delete(clientCfg, "inbounds") // no iPhone TUN in this test
			data, _ := json.Marshal(clientCfg)
			client, err := core.StartInstance("json", data)
			if err != nil {
				t.Fatal(err)
			}
			defer client.Close()
			transport := &http.Transport{DisableKeepAlives: true, DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
				d, err := xnet.ParseDestination("tcp:" + addr)
				if err != nil {
					return nil, err
				}
				return core.Dial(context.Background(), client, d)
			}}
			h := http.Client{Transport: transport, Timeout: 5 * time.Second}
			response, err := h.Get(dst.URL)
			if err != nil {
				t.Fatal(err)
			}
			defer response.Body.Close()
			body, err := io.ReadAll(response.Body)
			if err != nil || string(body) != "hellobpn-ok" {
				t.Fatal("unexpected response", err)
			}
		})
	}
}
