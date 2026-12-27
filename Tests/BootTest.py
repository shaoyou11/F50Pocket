"""Local fixtures only. Avoid contacting the real modem or relay."""
import hashlib
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time

with tempfile.TemporaryDirectory() as tmp, socket.socket(socket.AF_UNIX) as sock:
    root = Path(tmp)
    folder = "sms-notify-test"
    work = root / folder
    work.mkdir()
    sock.bind(str(root / "kano_root_shell.sock"))
    boot = root / "ufi_tools_boot.sh"
    original = "#!/bin/sh\n# preserve user settings\ntrue\n"
    boot.write_text(original)
    (root/"boot_id").write_text("boot-two")
    tool = root / "ufi_req"
    tool.write_text("""#!/bin/sh
case "$*" in
*user_shell*)
  case "$*" in *"-X POST"*) :;; *) exit 2;; esac
  cd "$MOCK_DIR/sms-notify-test" || exit 1
  sh monitor resume | grep -q ready && echo '{"result":{"content":"ready","done":true}}';;
*) echo '{"sms_unread_num":"3"}';;
esac
""")
    tool.chmod(0o700)
    (root/"jq").symlink_to("/usr/bin/jq")
    def fixture(file):
        return Path("App/"+file+".txt").read_text().replace("/sdcard",tmp).replace(
            "/data/data/com.minikano.f50_sms/files",tmp).replace("/proc/sys/kernel/random/boot_id",str(root/"boot_id"))
    script=fixture("BootTask").replace("@FOLDER@",folder).replace("@PORT@","2333").replace(
        "29cb291f5fa9e1c60f12c1ab048ebeda7011b19f8107cccf23c4a9e27f79f59b", hashlib.sha256(tool.read_bytes()).hexdigest()).replace("sleep 5","sleep 0.05")
    env=dict(os.environ, MOCK_DIR=tmp,folder=folder)
    def run(mode):
        return subprocess.check_output(["sh","-c",script],env=dict(env,mode=mode),timeout=4,text=True).strip()
    (work/"monitor").write_text(fixture("Monitor").replace("sleep 8","sleep 0.1"))
    (work/"active").write_text("old")
    (work/"session").write_text("boot-one")
    (work/"heartbeat").write_text(str(int(time.time())))
    assert run("check")=="off" and run("on")=="on" and run("on")=="on"
    assert boot.read_text().count("# F50Pocket SMS")==1 and run("check")=="on"
    # The client writes the one-shot test flag using the monitor's own user.
    (work/"test-on-boot").write_text("boot-two")
    normal=boot.read_text()
    boot.write_bytes(normal.replace("\n","\r\n").encode())
    assert run("check")=="on"
    boot.write_text(normal)
    (root/"boot_id").write_text("boot-three")
    (root/"curl").write_text("""#!/bin/sh
case "$*" in
*/boot) echo boot >> checks;;
*) echo other >> checks;;
esac
""")
    (root/"curl").chmod(0o700)
    subprocess.run(["sh",str(boot)],env=env,check=True,timeout=4)
    try:
        for _ in range(30):
            if run("check")=="restored":break
            time.sleep(.1)
        assert run("check")=="restored"
        assert (work/"active").read_text().strip()=="boot-three"
        time.sleep(.4)
        assert (work/"checks").read_text().split()==["boot"]
        assert not (work/"test-on-boot").read_text()
        assert run("off")=="off" and boot.read_text()==original
        assert run("on")=="on"
        edited=boot.read_text().replace("sleep 0.05","sleep 0.07")
        boot.write_text(edited)
        assert run("off")=="conflict" and boot.read_text()==edited
        print("PASS · 重启恢复、重复配置、回查、原样移除、并发变更保护")
    finally:
        (work/"active").write_text("stop")
        time.sleep(.35)
