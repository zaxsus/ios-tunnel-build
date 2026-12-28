package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"github.com/xtls/xray-core/core"
	"google.golang.org/protobuf/encoding/protowire"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
)

type Routing struct {
	Title, Strategy, Proxy, Direct, Block, Remote, Local string
	Global, Separate, Trim                               bool
}
type Options struct {
	Route             *Routing
	Memory, Idle, TCP int
	Sniff, Stats, LAN bool
	Assets, Password  string
}

func tokens(s string) []string {
	return strings.FieldsFunc(s, func(r rune) bool { return r == ',' || r == '\n' || r == ' ' || r == '\t' || r == '\r' })
}
func (r Routing) rules() []any {
	var rules []any
	for _, group := range []struct{ list, tag string }{{r.Block, "hb-block"}, {r.Direct, "hb-direct"}, {r.Proxy, "hb-proxy"}} {
		var domains, ips []string
		for _, v := range tokens(group.list) {
			_, ip := netip.ParseAddr(v)
			_, cidr := netip.ParsePrefix(v)
			if ip == nil || cidr == nil || strings.HasPrefix(v, "geoip:") {
				ips = append(ips, v)
			} else {
				if !strings.Contains(v, ":") {
					v = "domain:" + v
				}
				domains = append(domains, v)
			}
		}
		for k, values := range map[string][]string{"domain": domains, "ip": ips} {
			if len(values) > 0 {
				rules = append(rules, M{"type": "field", "outboundTag": group.tag, k: values})
			}
		}
	}
	fallback := "hb-direct"
	if r.Global {
		fallback = "hb-proxy"
	}
	return append(rules, M{"type": "field", "network": "tcp,udp", "outboundTag": fallback})
}
func configure(config string, o Options) ([]byte, error) {
	var m M
	if err := json.Unmarshal([]byte(config), &m); err != nil {
		return nil, err
	}
	m["log"] = M{"loglevel": "info", "access": "none", "maskAddress": "half"}
	in := m["inbounds"].([]any)[0].(M)
	if !o.Sniff {
		delete(in, "sniffing")
	}
	policy, _ := m["policy"].(M)
	if policy == nil {
		policy = M{}
	}
	levels, _ := policy["levels"].(M)
	if levels == nil {
		levels = M{}
	}
	level, _ := levels["0"].(M)
	if level == nil {
		level = M{}
	}
	level["connIdle"] = o.Idle
	levels["0"] = level
	policy["levels"] = levels
	if o.Stats {
		m["stats"] = M{}
		policy["system"] = M{"statsInboundUplink": true, "statsInboundDownlink": true}
	}
	m["policy"] = policy
	if r := o.Route; r != nil {
		outs := m["outbounds"].([]any)
		for _, raw := range outs {
			out := raw.(M)
			if out["tag"] == "hb-direct" || out["tag"] == "hb-block" || out["tag"] == "hb-proxy" || out["tag"] == "hb-dns" {
				return nil, fmt.Errorf("reserved tag")
			}
		}
		outs[0].(M)["tag"] = "hb-proxy"
		outs = append(outs, M{"protocol": "freedom", "tag": "hb-direct"}, M{"protocol": "blackhole", "tag": "hb-block"})
		rules := r.rules()
		if r.Separate {
			outs = append(outs, M{"protocol": "dns", "tag": "hb-dns"})
			rules = append([]any{M{"type": "field", "inboundTag": []string{"tun"}, "port": 53, "outboundTag": "hb-dns"}, M{"type": "field", "inboundTag": []string{"hb-local"}, "outboundTag": "hb-direct"}, M{"type": "field", "inboundTag": []string{"hb-remote"}, "outboundTag": "hb-proxy"}}, rules...)
			dns := M{"servers": []M{{"address": r.Local, "tag": "hb-local", "domains": localDomains(r.Direct), "skipFallback": true}, {"address": r.Remote, "tag": "hb-remote"}}, "disableFallbackIfMatch": true}
			m["dns"] = dns
		}
		m["routing"] = M{"domainStrategy": r.Strategy, "rules": rules}
		m["outbounds"] = outs
	}
	if o.LAN {
		accounts := []M{{"user": "hello", "pass": o.Password}}
		m["inbounds"] = append(m["inbounds"].([]any),
			M{"protocol": "socks", "tag": "lan", "listen": "0.0.0.0", "port": 10808, "settings": M{"auth": "password", "accounts": accounts}},
			M{"protocol": "http", "tag": "lan-http", "listen": "0.0.0.0", "port": 10809, "settings": M{"accounts": accounts}})

	}
	return json.Marshal(m)
}
func localDomains(direct string) []string {
	domains := []string{"domain:local", "domain:lan"}
	for _, v := range tokens(direct) {
		if strings.HasPrefix(v, "geoip:") || strings.Contains(v, "/") {
			continue
		}
		if _, err := netip.ParseAddr(v); err == nil {
			continue
		}
		if !strings.Contains(v, ":") {
			v = "domain:" + v
		}
		domains = append(domains, v)
	}
	return domains
}
func geoSubset(data []byte, selected map[string]bool) ([]byte, error) {
	var result []byte
	for len(data) > 0 {
		num, typ, header := protowire.ConsumeTag(data)
		if num != 1 || typ != protowire.BytesType || header < 0 {
			return nil, fmt.Errorf("invalid dat")
		}
		entry, n := protowire.ConsumeBytes(data[header:])
		if n < 0 {
			return nil, fmt.Errorf("invalid entry")
		}
		key, kind, offset := protowire.ConsumeTag(entry)
		if key != 1 || kind != protowire.BytesType || offset < 0 {
			return nil, fmt.Errorf("invalid category")
		}
		code, size := protowire.ConsumeString(entry[offset:])
		if size < 1 {
			return nil, fmt.Errorf("invalid name")
		}
		if selected == nil || selected[strings.ToLower(code)] {
			result = append(result, data[:header+n]...)
		}
		data = data[header+n:]
	}
	return result, nil
}
func prepareAssets(path string, r Routing) error {
	for _, file := range []string{"geoip", "geosite"} {
		input, err := os.ReadFile(filepath.Join(path, file+".dat"))
		if err != nil {
			return err
		}
		var selected map[string]bool
		if r.Trim {
			selected = map[string]bool{}
			for _, v := range tokens(r.Block + " " + r.Proxy + " " + r.Direct) {
				if strings.HasPrefix(v, file+":") {
					selected[strings.ToLower(strings.Split(strings.TrimPrefix(v, file+":"), "@")[0])] = true
				}
			}
		}
		data, err := geoSubset(input, selected)
		if err != nil {
			return err
		}
		if err = os.WriteFile(filepath.Join(path, "active", file+".dat"), data, 0600); err != nil {
			return err
		}
	}
	return nil
}
func validate(config string) error {
	_, err := core.LoadConfig("json", bytes.NewReader([]byte(config)))
	return err
}
