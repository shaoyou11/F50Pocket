"""Import the published protocol constant from an offline UFI-TOOLS checkout."""
import hashlib
from pathlib import Path
import plistlib
import re
import sys

root = Path(__file__).resolve().parents[1]
if len(sys.argv) != 2:
    sys.exit("用法 python3 scripts/configure.py 路径/API_Doc.md")
doc = Path(sys.argv[1]).read_text(encoding="utf-8")
for value in re.findall(r'"([^"\n]+)"', doc):
    if hashlib.sha256(value.encode()).hexdigest() == "260452c7e569cc51e7181673fffc598e9434696304817cf20e214fe038211f2e":
        (root / "App/UFIConfig.plist").write_bytes(plistlib.dumps({"value": value}))
        print("已生成本地协议配置")
        break
else:
    sys.exit("未识别协议版本，请核对 README 中的上游版本。")
