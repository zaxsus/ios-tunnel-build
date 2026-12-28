package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"github.com/xtls/xray-core/core"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"
)

type M = map[string]any
type Profile struct{ Name, Kind, Config, Description string }

func un64(s string) string {
	b, _ := base64.RawStdEncoding.DecodeString(strings.NewReplacer("-", "+", "_", "/").Replace(strings.TrimRight(s, "=")))
	return string(b)
}
func first(a ...string) string {
	for _, v := range a {
		if v != "" {
			return v
		}
	}
	return ""
}
func link(s string) (M, string, string) {
	var host, name, auth, proto, cipher string
	var port int
	q := url.Values{}
	if strings.HasPrefix(s, "vmess://") && !strings.Contains(s, "@") {
		var v M
		if json.Unmarshal([]byte(un64(strings.Split(s[8:], "#")[0])), &v) != nil {
			return nil, "", ""
		}
		f := func(k string) string {
			if v[k] == nil {
				return ""
			}
			return fmt.Sprint(v[k])
		}
		if first(f("aid"), "0") != "0" {
			return nil, "", ""
		}
		host, name, auth, proto, cipher = f("add"), f("ps"), f("id"), "vmess", f("scy")
		port, _ = strconv.Atoi(f("port"))
		for k, l := range map[string]string{"security": "tls", "type": "net", "host": "host", "path": "path", "sni": "sni", "fp": "fp", "alpn": "alpn", "serviceName": "path", "headerType": "type"} {
			q.Set(k, f(l))
		}
	} else {
		u, e := url.Parse(s)
		if e != nil || u.User == nil {
			return nil, "", ""
		}
		host, name, proto, auth = u.Hostname(), u.Fragment, u.Scheme, u.User.Username()
		if p, ok := u.User.Password(); ok {
			auth += ":" + p
		}
		q = u.Query()
		port, _ = strconv.Atoi(u.Port())
		if proto == "hy2" || proto == "hysteria2" {
			proto = "hysteria"
			if u.Port() == "" {
				port = 443
			}
			q.Set("type", "hysteria")
			q.Set("security", "tls")
		} else if proto == "hysteria" {
			return nil, "", ""
		}
		cipher = q.Get("scy")
	}
	g := q.Get
	if host == "" || auth == "" || port < 1 || port > 65535 || (g("obfs") != "" && (proto != "hysteria" || g("obfs") != "salamander" || g("obfs-password") == "")) || g("pinSHA256") != "" || g("insecure") == "1" || g("allowInsecure") == "1" {
		return nil, "", ""
	}
	settings := M{"address": host, "port": port}
	sec, network := first(g("security"), "none"), first(g("type"), "tcp")
	stream := M{}
	switch proto {
	case "vless":
		settings["id"] = auth
		settings["encryption"] = first(g("encryption"), "none")
		settings["flow"] = g("flow")
	case "vmess":
		settings["id"] = auth
		settings["security"] = first(cipher, "auto")
	case "trojan":
		settings["password"] = auth
		if g("security") == "" {
			sec = "tls"
		}
	case "hysteria":
		settings["version"] = 2
		if g("obfs") == "salamander" {
			stream["finalmask"] = M{"udp": []M{{"type": "salamander", "settings": M{"password": g("obfs-password")}}}}
		}
		stream["hysteriaSettings"] = M{"version": 2, "auth": auth}
	case "ss":
		proto = "shadowsocks"
		if !strings.Contains(auth, ":") {
			auth = un64(auth)
		}
		method, password, ok := strings.Cut(auth, ":")
		if !ok || g("plugin") != "" {
			return nil, "", ""
		}
		settings["method"] = method
		settings["password"] = password
	default:
		return nil, "", ""
	}
	stream["network"] = network
	stream["security"] = sec
	switch network {
	case "tcp", "raw":
		if g("headerType") == "http" {
			stream["tcpSettings"] = M{"header": M{"type": "http", "request": M{"path": []string{first(g("path"), "/")}, "headers": M{"Host": []string{first(g("host"), host)}}}}}
		}
	case "ws", "httpupgrade", "xhttp", "splithttp":
		opt := M{"host": g("host"), "path": g("path")}
		if strings.Contains(network, "http") && network != "httpupgrade" {
			opt["mode"] = g("mode")
			if g("extra") != "" {
				var extra M
				if json.Unmarshal([]byte(g("extra")), &extra) != nil {
					return nil, "", ""
				}
				opt["extra"] = extra
			}
		}
		stream[network+"Settings"] = opt
	case "grpc":
		stream["grpcSettings"] = M{"serviceName": g("serviceName"), "authority": g("authority"), "multiMode": g("mode") == "multi"}
	case "kcp":
		stream["kcpSettings"] = M{"seed": g("seed")}
	case "hysteria":
		if proto != "hysteria" {
			return nil, "", ""
		}
	default:
		return nil, "", ""
	}
	tls := M{"serverName": first(g("sni"), g("host"), host)}
	if g("fp") != "" {
		tls["fingerprint"] = g("fp")
	}
	switch sec {
	case "tls":
		if g("alpn") != "" {
			tls["alpn"] = strings.Split(g("alpn"), ",")
		}
		stream["tlsSettings"] = tls
	case "reality":
		tls["fingerprint"] = first(g("fp"), "chrome")
		tls["password"] = g("pbk")
		tls["shortId"] = g("sid")
		tls["spiderX"] = g("spx")
		tls["mldsa65Verify"] = g("pqv")
		stream["realitySettings"] = tls
	case "none":
	default:
		return nil, "", ""
	}
	kind := strings.ToUpper(proto)
	if proto == "shadowsocks" {
		kind = "Shadowsocks"
	}
	if proto == "trojan" {
		kind = "Trojan"
	}
	if proto == "vmess" {
		kind = "VMess"
	}
	if proto == "hysteria" {
		kind = "Hysteria 2"
	} else if sec != "none" {
		kind += " · " + strings.ToUpper(sec)
	}
	return M{"outbounds": []any{M{"tag": "proxy", "protocol": proto, "settings": settings, "streamSettings": stream}}}, first(name, host), kind
}

// Migrate the common single-peer representation from earlier Xray JSON.
func normalize(out M) bool {
	settings, ok := out["settings"].(M)
	if !ok {
		return true
	}
	key := "vnext"
	switch out["protocol"] {
	case "vmess", "vless":
	case "trojan", "shadowsocks":
		key = "servers"
	default:
		return true
	}
	if settings[key] == nil {
		return true
	}
	peers, ok := settings[key].([]any)
	if !ok || len(peers) != 1 {
		return false
	}
	peer, ok := peers[0].(M)
	if !ok {
		return false
	}
	if key == "vnext" {
		users, ok := peer["users"].([]any)
		if !ok || len(users) != 1 {
			return false
		}
		user, ok := users[0].(M)
		if !ok {
			return false
		}
		if aid := user["alterId"]; aid != nil && fmt.Sprint(aid) != "0" {
			return false
		}
		for k, v := range user {
			peer[k] = v
		}
		delete(peer, "users")
	}
	out["settings"] = peer
	return true
}

// Match standalone service markers only, never credentials, hostnames or routing rules.
var appMarker = regexp.MustCompile(`(?i)(^|[^\p{L}\p{N}])no[\s_-]+app($|[^\p{L}\p{N}])`)

func markedFields(m M) bool {
	for _, key := range []string{"remark", "remarks", "name", "ps", "tag", "tags"} {
		switch v := m[key].(type) {
		case string:
			if appMarker.MatchString(v) {
				return true
			}
		case []any:
			for _, tag := range v {
				if t, ok := tag.(string); ok && appMarker.MatchString(t) {
					return true
				}
			}
		}
	}
	return false
}

func hiddenHost(name, config string) bool {
	if appMarker.MatchString(name) {
		return true
	}
	var m M
	if json.Unmarshal([]byte(config), &m) != nil {
		return false
	}
	if markedFields(m) {
		return true
	}
	outs, _ := m["outbounds"].([]any)
	if len(outs) > 0 {
		first, _ := outs[0].(M)
		return markedFields(first)
	}
	return false
}

func markedLink(s string) bool {
	if strings.HasPrefix(s, "{") {
		return false
	}
	if strings.HasPrefix(s, "vmess://") && !strings.Contains(s, "@") {
		var v M
		if json.Unmarshal([]byte(un64(strings.Split(s[8:], "#")[0])), &v) == nil && markedFields(v) {
			return true
		}
	}
	u, err := url.Parse(s)
	if err != nil {
		return false
	}
	if appMarker.MatchString(u.Fragment) {
		return true
	}
	for key, values := range u.Query() {
		if key == "tag" || key == "tags" || key == "remark" || key == "remarks" {
			for _, v := range values {
				if appMarker.MatchString(v) {
					return true
				}
			}
		}
	}
	return false
}

// Remnawave appends this field after the encoded remark. Preserve literal "+" in Base64.
func splitDescription(s string) (string, string) {
	hash := strings.IndexByte(s, '#')
	if hash < 0 {
		return s, ""
	}
	title, data, ok := strings.Cut(s[hash+1:], "?serverDescription=")
	if !ok {
		return s, ""
	}
	clean := s[:hash+1] + title
	raw, err := url.PathUnescape(data)
	if err != nil || len(raw) > 4096 {
		return clean, ""
	}
	decoded, err := base64.RawStdEncoding.DecodeString(strings.NewReplacer("-", "+", "_", "/").Replace(strings.TrimRight(raw, "=")))
	if err != nil || !utf8.Valid(decoded) {
		return clean, ""
	}
	return clean, strings.TrimSpace(string(decoded))
}

func profile(s string) (p Profile) {
	defer func() {
		if recover() != nil {
			p = Profile{}
		}
	}()
	var m M
	name, kind := "Xray", "JSON"
	var description string
	if strings.HasPrefix(s, "{") {
		if json.Unmarshal([]byte(s), &m) != nil {
			return
		}
		if meta, ok := m["meta"].(M); ok {
			description, _ = meta["serverDescription"].(string)
			delete(meta, "serverDescription")
			if len(meta) == 0 {
				delete(m, "meta")
			}
		}
		if description == "" {
			description, _ = m["serverDescription"].(string)
		}
		delete(m, "serverDescription")
		if v, ok := m["remarks"].(string); ok {
			name = v
		}
		if v, ok := m["remark"].(string); ok {
			name = v
		}
		if m["protocol"] != nil {
			m = M{"outbounds": []any{m}}
		}
	} else {
		s, description = splitDescription(s)
		m, name, kind = link(s)
	}
	outs, ok := m["outbounds"].([]any)
	if !ok || len(outs) == 0 {
		return
	}
	for _, out := range outs {
		obj, ok := out.(M)
		if !ok || !normalize(obj) {
			return
		}
	}
	for i, raw := range outs {
		obj := raw.(M)
		if name == "Xray" && i == 0 {
			if settings, ok := obj["settings"].(M); ok {
				if addr, ok := settings["address"].(string); ok {
					name = addr
				}
			}
		}
	}
	for _, key := range []string{"env", "geodata", "api", "metrics", "reverse", "observatory", "burstObservatory", "inbound", "inboundDetour"} {
		delete(m, key)
	}
	m["log"] = M{"loglevel": "none"}
	m["inbounds"] = []any{M{"tag": "tun", "protocol": "tun", "settings": M{"name": "utun", "mtu": 1400}, "sniffing": M{"enabled": true, "destOverride": []string{"http", "tls", "quic"}, "routeOnly": true}}}
	b, e := json.Marshal(m)
	if e != nil {
		return
	}
	if _, e = core.LoadConfig("json", bytes.NewReader(b)); e != nil {
		if m["routing"] == nil && m["dns"] == nil {
			return
		}
		check := M{"inbounds": m["inbounds"], "outbounds": outs}
		candidate, _ := json.Marshal(check)
		if validate(string(candidate)) != nil {
			return
		}
		// Keep the full profile, including routing, for runtime validation.
		// A custom routing profile can replace provider rules that need geo assets.
	}
	return Profile{Name: name, Kind: kind, Config: string(b), Description: strings.TrimSpace(description)}
}

type Result struct {
	Items   []Profile
	Skipped int
	Hidden  int
}

func parse(s string) Result {
	r := Result{Items: []Profile{}}
	s = strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(s), "\ufeff"))
	if !strings.Contains(s, ":") && !strings.HasPrefix(s, "[") {
		s = strings.TrimSpace(un64(strings.Join(strings.Fields(s), "")))
	}
	lines := strings.Split(s, "\n")
	if strings.HasPrefix(s, "{") {
		lines = []string{s}
	}
	if strings.HasPrefix(s, "[") {
		var a []json.RawMessage
		if json.Unmarshal([]byte(s), &a) == nil {
			lines = nil
			for _, v := range a {
				var link string
				if json.Unmarshal(v, &link) == nil {
					lines = append(lines, link)
				} else {
					lines = append(lines, string(v))
				}
			}
		}
	}
	for _, l := range lines {
		l = strings.TrimSpace(l)
		if l == "" || strings.HasPrefix(l, "#") {
			continue
		}
		if len(r.Items) >= 300 {
			r.Skipped++
			continue
		}
		if markedLink(l) {
			r.Hidden++
			continue
		}
		p := profile(l)
		if p.Config == "" {
			r.Skipped++
		} else if hiddenHost(p.Name, p.Config) {
			r.Hidden++
		} else {
			r.Items = append(r.Items, p)
		}
	}
	return r
}
