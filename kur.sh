#!/bin/zsh
# MacEverythingApp'i derleyip /Applications'a kurar ve oradan açar.
#
#   ./kur.sh
#
# Neden Xcode'dan çalıştırmak yerine bu? Xcode'un başlattığı uygulama için macOS, Giriş İzleme ve
# Sistem Sesi Kaydı izinlerini Xcode adına sorar ve uygulama o listelere girmez. Ayrıca otomatik
# başlatma Xcode'un geçici derleme klasörünü gösterir. /Applications'tan açılan kopyada ikisi de doğru çalışır.
set -e
cd "$(dirname "$0")"

APP_NAME="MacEverythingApp"
DEST="/Applications/$APP_NAME.app"
BUILD_DIR="$PWD/build"

# Xcode Command Line Tools seçiliyse tam Xcode'u kullan.
if ! xcodebuild -version >/dev/null 2>&1; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

echo "▸ Temiz Release derlemesi"
xcodebuild -project "$APP_NAME.xcodeproj" -scheme MyApp -configuration Release \
  -derivedDataPath "$BUILD_DIR" clean build -quiet
BUILT="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
[[ -d "$BUILT" ]] || { echo "✘ Derlenen uygulama bulunamadı: $BUILT"; exit 1; }

# Sabit yerel sertifikayla imzala. Geçici (ad-hoc) imzada uygulamanın kimliği her derlemede değişir ve
# macOS verilen izinleri (Erişilebilirlik, Giriş İzleme, Tam Disk Erişimi) unutur. Sertifikayla kimlik
# "bu ad + bu sertifika" olur; yeni sürümlerde izinler kalır.
SIGN_ID="MacEverythingApp Local Signing"
if security find-identity -p codesigning | grep -q "\"$SIGN_ID\""; then
  echo "▸ İmzalanıyor: $SIGN_ID"
  codesign --force --sign "$SIGN_ID" --timestamp=none "$BUILT"
  codesign --verify --strict "$BUILT"
else
  echo "⚠ '$SIGN_ID' sertifikası bulunamadı; geçici imzayla kuruluyor (izinler her kurulumda sıfırlanır)."
fi

echo "▸ Çalışan kopya kapatılıyor"
# macOS süreç adını 15 karaktere kısalttığı için adla değil yolla eşleştir (Xcode'dan açılmış kopyalar dahil).
PATTERN="$APP_NAME.app/Contents/MacOS/$APP_NAME"
pkill -f "$PATTERN" 2>/dev/null || true
for i in {1..20}; do pgrep -f "$PATTERN" >/dev/null || break; sleep 0.25; done
pkill -9 -f "$PATTERN" 2>/dev/null || true

echo "▸ $DEST'a kuruluyor"
if [[ -d "$DEST" ]]; then
  # Eski kopya silinmez, Çöp Sepeti'ne gider.
  mv "$DEST" "$HOME/.Trash/$APP_NAME $(date +%Y-%m-%d_%H.%M.%S).app"
fi
ditto "$BUILT" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

echo "▸ Açılıyor"
open "$DEST"
echo "✔ Kuruldu: $DEST"
echo "  İlk açılışta izin ekranından izinleri verin (Sistem Ayarları her yeni kurulumda yeniden isteyebilir)."
