#!/bin/sh
# Build tooling/bin/libcpaac.so: the wireless CarPlay media-audio / Siri / calls shim (cpaac.c, GPL-3.0-or-later,
# from the ioniq5-mods iap2-bridge share via addioCable-HyundaiCarplay) for the head unit's AppProjection.
#
# On the car (carplay/worker.sh, CP_AUDIO_SHIM=1) it is bind-mounted over /app/lib/libCarPlayAppFramework.so and
# loads the genuine framework, copied to RAM, from CPAAC_FW_REAL by absolute path (its DT_NEEDED). Built in
# debian:jessie (glibc 2.19 < the car's 2.25) like our other in-process libraries; nothing from the car's firmware
# is used: GStreamer is looked up at run time (dlsym), the framework is a stub with the right SONAME at link time.
# libopus 1.6.1 (BSD, the microphone's Opus encoder; the car has none) is compiled in from the release tarball,
# sha256-checked, with its symbols hidden.
# Env: CPAAC_JOBS (default 4), CPAAC_TIMEOUT (seconds, default 1200), OPUS_TARBALL (a local copy, else downloaded).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../../.." && pwd)
OUT="$ROOT/tooling/bin/libcpaac.so"
JOBS=${CPAAC_JOBS:-4}
TMO=${CPAAC_TIMEOUT:-1200}
OPUS_VER=1.6.1
OPUS_SHA=6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1
# the RAM copy of the genuine framework (worker.sh stages it there; /run is an exec-capable tmpfs on the car)
FW_REAL=/run/.ndg_cp_fw/libCarPlayAppFramework.real.so
mkdir -p "$(dirname "$OUT")"
# under the repo, not /tmp: in a containerised builder docker runs on the host daemon, which sees the repo path only
mkdir -p "$ROOT/tooling/builds/out"; W=$(mktemp -d "$ROOT/tooling/builds/out/cpaac.XXXXXX")
trap 'rm -rf "$W"' EXIT INT TERM

T="$W/opus-$OPUS_VER.tar.gz"
if [ -n "${OPUS_TARBALL:-}" ]; then cp "$OPUS_TARBALL" "$T"
else
  for n in 1 2 3; do
    curl -fsSL --connect-timeout 20 --max-time 180 -o "$T" "https://downloads.xiph.org/releases/opus/opus-$OPUS_VER.tar.gz" && break
    echo "  opus download try $n failed" >&2; sleep $((n * 5))
  done
fi
echo "$OPUS_SHA  $T" | sha256sum -c - >/dev/null 2>&1 || { echo "opus-$OPUS_VER.tar.gz: missing or sha256 mismatch" >&2; exit 1; }
tar -xzf "$T" -C "$W"
cp "$HERE/cpaac.c" "$W/cpaac.c"

cat > "$W/build.sh" <<EOF
set -eu
if ! command -v gcc >/dev/null 2>&1 || ! command -v make >/dev/null 2>&1; then
  sed -i 's|deb.debian.org|archive.debian.org|g; s|security.debian.org|archive.debian.org|g; /jessie-updates/d' /etc/apt/sources.list 2>/dev/null || true
  apt-get -o Acquire::Check-Valid-Until=false update >/dev/null 2>&1 || true
  apt-get -o Acquire::Check-Valid-Until=false --allow-unauthenticated --force-yes install -y --no-install-recommends gcc libc6-dev binutils make >/dev/null
fi
cd /w
O=opus-$OPUS_VER
SRCS=\$(cd \$O && printf 'include celt_sources.mk\ninclude silk_sources.mk\ninclude opus_sources.mk\nall:\n\t@echo \$(CELT_SOURCES) \$(SILK_SOURCES) \$(SILK_SOURCES_FLOAT) \$(OPUS_SOURCES) \$(OPUS_SOURCES_FLOAT)\n' | make -s -f - all)
OF="-std=gnu99 -O2 -fPIC -fvisibility=hidden -fno-stack-protector -U_FORTIFY_SOURCE -DOPUS_BUILD -DUSE_ALLOCA -DHAVE_LRINTF -DHAVE_LRINT -DPACKAGE_VERSION=\"$OPUS_VER\" -DOPUS_EXPORT= -I\$O/include -I\$O/celt -I\$O/silk -I\$O/silk/float"
mkdir -p obj
export OF O
printf '%s\n' \$SRCS | xargs -P $JOBS -I{} sh -c 'gcc \$OF -c "\$O/{}" -o "obj/\$(echo {} | tr / _).o"'
[ "\$(ls obj | wc -l)" = "\$(echo \$SRCS | wc -w)" ] || { echo "libopus: not every file compiled" >&2; exit 1; }
echo 'void cpaac_framework_stub(void) {}' > fwstub.c
gcc -shared -fPIC -nostdlib -Wl,-soname,$FW_REAL -o fwstub.so fwstub.c
gcc -shared -fPIC -O2 -std=gnu99 -Wall -Wextra -Wno-unused-parameter -fno-stack-protector -U_FORTIFY_SOURCE -fvisibility=hidden \
  -Wl,-soname,libcpaac.so -Wl,-z,now -Wl,--no-undefined -I\$O/include -o libcpaac.so cpaac.c obj/*.o \
  -Wl,--no-as-needed ./fwstub.so -ldl -lpthread -lm
strip --strip-unneeded libcpaac.so
chown -R $(id -u):$(id -g) /w
EOF
timeout "$TMO" docker run --rm --name "ndg-cpaac-$$" -v "$W:/w" debian:jessie /bin/sh /w/build.sh

SO="$W/libcpaac.so"
echo "== AUDIT libcpaac.so =="
V=$(objdump -T "$SO" | grep -oE 'GLIBC_[0-9.]+' | sort -Vu | tail -1); echo "  max GLIBC symbol: $V"
[ "$(printf '%s\nGLIBC_2.25\n' "$V" | sort -V | tail -1)" = GLIBC_2.25 ] || { echo "  FAIL: needs $V (> the car's 2.25)" >&2; exit 1; }
nm -D --defined-only "$SO" | grep -q ' opus_' && { echo "  FAIL: libopus symbols exported" >&2; exit 1; }
readelf -dW "$SO" | grep -qF "Shared library: [$FW_REAL]" || { echo "  FAIL: $FW_REAL is not NEEDED" >&2; exit 1; }
readelf -dW "$SO" | grep -q 'rw_data' && { echo "  FAIL: a /rw_data path in the dynamic section" >&2; exit 1; }
grep -a -q -e '/home/' -e '/rw_data' -e '/dev/ttyS' "$SO" && { echo "  FAIL: build-host, flash or UART path inside" >&2; exit 1; }
echo "  PASS: glibc <= 2.25, opus hidden, NEEDED $FW_REAL, no flash / UART / host paths"
echo "  exports: $(nm -D --defined-only "$SO" | grep -c ' T ') functions"
cp "$SO" "$OUT.new" && mv -f "$OUT.new" "$OUT"
echo "built $OUT ($(stat -c %s "$OUT") bytes) sha256 $(sha256sum "$OUT" | cut -c1-64)"
