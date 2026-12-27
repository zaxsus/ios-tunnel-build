"""Apply a limit to incoming TUN TCP flows in the pinned Xray build."""
from pathlib import Path
import shutil
import subprocess

source = Path(subprocess.check_output(
    ["go", "list", "-m", "-f", "{{.Dir}}", "github.com/xtls/xray-core"], text=True
).strip()) / "proxy/tun/stack.go"
code = source.read_text()
anchor = "s.conns[f] = c"
assert code.count(anchor) == 1
code = code.replace('"context"', '"context"\n "os"\n "strconv"', 1)
code = code.replace(anchor, """if limit, _ := strconv.Atoi(os.Getenv("HELLOBPN_TCP_MAX")); limit > 0 && len(s.conns) >= limit {
        s.mu.Unlock()
        s.refuse(f, seg)
        return
    }
    s.conns[f] = c""")
out = Path("../Build").resolve()
out.mkdir(exist_ok=True)
copy = out / "xray"
if not copy.exists():
    shutil.copytree(source.parents[2], copy, copy_function=shutil.copyfile)
patched = copy / "proxy/tun/stack.go"
patched.chmod(0o644)
patched.write_text(code)
shutil.copyfile("go.sum",out / "ios.sum")
(out / "ios.mod").write_text(Path("go.mod").read_text() + "\nreplace github.com/xtls/xray-core => ../Build/xray\n")
