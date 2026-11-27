#!/data/data/com.termux/files/usr/bin/bash
# Build APK BeritaScroll langsung di Termux (tanpa Gradle / Android Studio)
set -e
cd "$(dirname "$0")"
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
APK_NAME="BeritaScroll.apk"

echo "==> [1/8] Memasang paket yang dibutuhkan"
for p in openjdk-17 aapt apksigner d8 zipalign unzip termux-api; do
  pkg install -y "$p" >/dev/null 2>&1 || echo "   (lewati paket $p)"
done
command -v javac  >/dev/null || { echo "javac tidak ada: jalankan 'pkg install openjdk-17'"; exit 1; }
command -v aapt   >/dev/null || { echo "aapt tidak ada: jalankan 'pkg install aapt'"; exit 1; }
command -v d8     >/dev/null || { echo "d8 tidak ada: jalankan 'pkg install d8'"; exit 1; }
command -v apksigner >/dev/null || { echo "apksigner tidak ada: jalankan 'pkg install apksigner'"; exit 1; }

echo "==> [2/8] Mencari android.jar"
AJ=""
for c in "$PREFIX/share/aapt/android.jar" "$HOME/android.jar" "$PWD/android.jar"; do [ -f "$c" ] && AJ="$c" && break; done
[ -z "$AJ" ] && AJ="$(find "$PREFIX" -name android.jar 2>/dev/null | head -1)"
if [ -z "$AJ" ]; then
  echo "   Mengunduh android.jar..."
  curl -L -o "$HOME/android.jar" "https://github.com/Sable/android-platform-jars/raw/master/android-28/android.jar"
  AJ="$HOME/android.jar"
fi
echo "   $AJ"

echo "==> [3/8] Keystore"
mkdir -p keystore
if [ ! -f keystore/berita.jks ]; then
  PASS="$(head -c 18 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 16)"
  echo "$PASS" > keystore/pass.txt
  keytool -genkeypair -keystore keystore/berita.jks -alias beritakey -keyalg RSA -keysize 2048 \
    -validity 36500 -storepass "$PASS" -keypass "$PASS" \
    -dname "CN=BeritaScroll, OU=App, O=BeritaScroll, C=ID"
  echo "   Keystore baru dibuat (password di keystore/pass.txt, SIMPAN file ini!)"
fi
PASS="$(cat keystore/pass.txt)"

echo "==> [4/8] Paket resource + manifest"
rm -rf build; mkdir -p build/classes
aapt package -f -M AndroidManifest.xml -S res -I "$AJ" -F build/unsigned.apk

echo "==> [5/8] Kompilasi Java"
javac -Xlint:-options -source 8 -target 8 -cp "$AJ" -d build/classes $(find src -name '*.java')

echo "==> [6/8] Konversi ke DEX"
d8 --release --min-api 24 --lib "$AJ" --output build $(find build/classes -name '*.class')
(cd build && aapt add unsigned.apk classes.dex >/dev/null)

echo "==> [7/8] Align + tanda tangan"
if command -v zipalign >/dev/null; then zipalign -f -p 4 build/unsigned.apk build/aligned.apk
else cp build/unsigned.apk build/aligned.apk; fi
apksigner sign --ks keystore/berita.jks --ks-pass "pass:$PASS" --key-pass "pass:$PASS" \
  --out build/signed.apk build/aligned.apk
apksigner verify build/signed.apk && echo "   Tanda tangan OK"

echo "==> [8/8] Simpan ke folder Download"
DL="$HOME/storage/downloads"
if [ ! -d "$DL" ]; then termux-setup-storage; sleep 5; fi
[ -d "$DL" ] || DL="/sdcard/Download"
cp build/signed.apk "$DL/$APK_NAME"
echo
echo "SELESAI: $DL/$APK_NAME"
echo "Membuka installer paket..."
termux-open --view --content-type application/vnd.android.package-archive "$DL/$APK_NAME" \
  || echo "Buka manual lewat File Manager > Download > $APK_NAME"
