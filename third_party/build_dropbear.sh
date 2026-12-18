#!/bin/sh
# dropbear (MIT licence) from upstream source, static (musl), with ONE patch: checkpubkeyperms() returns success, so the
# key directory may live on the car's tmpfs / FAT stick whose permissions dropbear's StrictModes-style walk rejects.
# Output: tooling/bin/dropbear + tooling/bin/dropbearkey.   Usage: third_party/build_dropbear.sh   (needs docker)
set -eu
V=${DROPBEAR_VER:-2026.94}
SHA=${DROPBEAR_SHA256:-e098034a843699200c8c977a991fff73159735bf795d5f72ef672c41a6b1ae81}   # of dropbear-2026.94.tar.bz2
OUT=$(cd "$(dirname "$0")/../tooling/bin" && pwd)
docker run --rm -v "$OUT":/out alpine:3.20 /bin/sh -euc "
  apk add --no-cache build-base curl bzip2 zlib-dev zlib-static >/dev/null
  # upstream, then dropbear's official mirror (upstream answered HTTP 525 in a CI run); 3 tries each; sha256 pinned
  cd /tmp; ok=0
  for u in https://matt.ucc.asn.au/dropbear/releases https://dropbear.nl/mirror/releases; do
    curl -fsSL --retry 3 --retry-delay 5 -m 120 -o db.tar.bz2 \$u/dropbear-$V.tar.bz2 && echo '$SHA  db.tar.bz2' | sha256sum -c - >/dev/null && { ok=1; break; }
    echo \"dropbear source: \$u failed, trying the next\"; done
  [ \$ok = 1 ] || { echo 'dropbear source: no mirror gave the pinned tarball'; exit 1; }
  tar xjf db.tar.bz2 && cd dropbear-$V
  # the patch (svr-authpubkey.c): first statement of checkpubkeyperms() = return success
  sed -i '/^static int checkpubkeyperms() {/a\\	return DROPBEAR_SUCCESS; /* NDG: key dir on tmpfs/FAT, see features/ssh-enablement */' src/svr-authpubkey.c 2>/dev/null \
    || sed -i '/^static int checkpubkeyperms() {/a\\	return DROPBEAR_SUCCESS;' svr-authpubkey.c
  grep -n -A1 '^static int checkpubkeyperms() {' src/svr-authpubkey.c svr-authpubkey.c 2>/dev/null | grep -q 'return DROPBEAR_SUCCESS' || { echo 'patch did not apply'; exit 1; }
  ./configure --enable-static --disable-wtmp --disable-lastlog >/dev/null
  make -j4 PROGRAMS='dropbear dropbearkey' STATIC=1 >/dev/null
  strip dropbear dropbearkey && cp dropbear dropbearkey /out/ && chown $(id -u):$(id -g) /out/dropbear /out/dropbearkey"
echo "built $OUT/dropbear $OUT/dropbearkey (dropbear $V + checkpubkeyperms patch)"
