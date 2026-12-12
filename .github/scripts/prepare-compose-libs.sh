#!/usr/bin/env bash
# 为「上游 NexioUI 0.1.8 没有可用 JitPack 制品」兜底。
#
# 事实链：
#   1. NexioUI tag 0.1.8 的版本目录把 softglass 钉在 0.1.6，代码里却调了
#      Modifier.layerBackdrop(backdrop, alwaysRecord = true)；
#   2. 已发布的 SoftGlass（0.1.0 ~ 0.1.7）全都只有 layerBackdrop(backdrop, recordKey,
#      mustRecord, recordScale)，没有 alwaysRecord 参数；
#   3. 于是 JitPack 编 nexioui:0.1.8 直接失败，坐标 404，主工程与 NexioUI 都会卡在
#      「alwaysRecord 参数不存在」。
#
# 做法：把 SoftGlass 0.1.7 与 NexioUI 0.1.8 的源码克隆到仓库的兄弟目录，主工程的
# settings.gradle.kts 里 includeLocalBuild("../softglass" / "../nexioui") 会自动切成
# 复合构建，再用源码补丁给 SoftGlass 补上 alwaysRecord（等价 mustRecord = { true }）。
# 这样 nexioui 0.1.8 与主工程都能编过，等上游正式发布带该参数的 SoftGlass 后，
# 这个脚本可以直接删掉。
set -euo pipefail

PARENT="$(cd "$(dirname "${GITHUB_WORKSPACE:-$(pwd)}")" && pwd)"

rm -rf "$PARENT/softglass" "$PARENT/nexioui"
git clone --depth 1 --branch 0.1.7 https://github.com/HaoZai000/SoftGlass.git "$PARENT/softglass"
git clone --depth 1 --branch 0.1.8 https://github.com/HaoZai000/NexioUI.git "$PARENT/nexioui"

# 两份仓库的 gradle wrapper 指向腾讯镜像，境外 runner 拉不动：换官方地址并放宽超时。
for f in "$PARENT/softglass/gradle/wrapper/gradle-wrapper.properties" \
         "$PARENT/nexioui/gradle/wrapper/gradle-wrapper.properties"; do
    sed -i -e 's#https://mirrors.cloud.tencent.com/gradle/#https://services.gradle.org/distributions/#' \
           -e 's#networkTimeout=10000#networkTimeout=60000#' "$f"
done

# NexioUI 0.1.8 自己把 softglass 钉在 0.1.6，口径对齐到 0.1.7（复合构建下版本会被替换，
# 这里改成一致的版本只为让日志和本地复现对得上）。
sed -i 's/^softglass = "0.1.6"/softglass = "0.1.7"/' "$PARENT/nexioui/gradle/libs.versions.toml"
grep -nE '^(kotlin|softglass|composeMultiplatform|agp) =' "$PARENT/nexioui/gradle/libs.versions.toml"

python3 - "$PARENT/softglass/src/commonMain/kotlin/com/haooz/softglass/backdrop/backdrops/LayerBackdropModifier.kt" <<'PY'
import pathlib
import sys

p = pathlib.Path(sys.argv[1])
src = p.read_text(encoding="utf-8")

old = """    recordScale: Float = backdrop.recordScale,
): Modifier = this then LayerBackdropElement(backdrop, recordKey, mustRecord, recordScale)"""

new = """    recordScale: Float = backdrop.recordScale,
    // alwaysRecord：每帧强制录制，等价于 mustRecord = { true }。
    // NexioUI 0.1.8 与 NexioCourse 都按这个签名调用，补在这里免得两边各自改。
    alwaysRecord: Boolean = false,
): Modifier = this then LayerBackdropElement(
    backdrop,
    recordKey,
    if (alwaysRecord) ({ true }) else mustRecord,
    recordScale,
)"""

if "alwaysRecord" not in src:
    assert old in src, "LayerBackdropModifier.kt 结构与预期不符，补丁需要人工确认"
    p.write_text(src.replace(old, new, 1), encoding="utf-8")
print("SoftGlass alwaysRecord 补丁：已就位")
PY
