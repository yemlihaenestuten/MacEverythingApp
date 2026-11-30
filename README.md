# MacEverythingApp

macOS için menü çubuğu uygulaması: sistem durumu, çentik paneli ve günlük küçük araçlar tek yerde.

## Özellikler

- **Menü çubuğu:** CPU, RAM, sıcaklık, pil süresi (şarj olurken dolmasına kalan süre) ve boş disk alanı.
- **Menü:** CPU / RAM / disk / pil göstergeleri, ağ hızı, pil sağlığı ve güç tüketimi.
- **Çentik paneli:** çentiğin üzerine gelince açılır; sistem özeti, pano geçmişi, dosya rafı (dosyaları çentiğe sürükleyip sonra istediğin yere sürükle) ve hızlı düğmeler.
- **Pano geçmişi:** metin, bağlantı, dosya ve görsel; tıklayınca panoya kopyalar, ⌘V ile yapıştırılır.
- **Fan kontrolü:** Otomatik / Tam güç (isteğe bağlı parolasız yardımcıyla).
- **Uyanık tutma**, **ekranı zamanlayarak kapatma**.
- **Pencere yerleştirme:** sol / sağ / üst / alt yarım, ekranı kapla, tam ekran, ortala; kısayol atanabilir.
- **Finder kısayolları:** Return ile aç, F2 ile yeniden adlandır, Ctrl+C/V/X/Z, Backspace ile Çöp Sepeti'ne taşı.
- **Temizlik modu:** ekranı silerken klavye ve trackpad'i belirli bir süre kilitler (Esc'ye 5 sn basılı tutmak acil çıkış).
- **Ses karıştırıcısı:** uygulama başına ses düzeyi ve susturma.
- **Temizleyici:** önbellek ve günlük klasörlerini Çöp Sepeti'ne taşır; macOS'un kendi servis önbelleklerine dokunmaz.

## Gereksinimler

- macOS 27 ve Xcode 27
- Uygulama App Sandbox dışında çalışır (SMC, erişilebilirlik ve olay yakalama için gerekli).

## Derleme ve kurulum

```bash
./kur.sh
```

Betik temiz bir Release derlemesi yapar, uygulamayı imzalar, çalışan kopyayı kapatır, `/Applications`'a kurar ve açar. Xcode'dan çalıştırmak yerine bunu kullanın: Xcode'un başlattığı uygulama için macOS bazı izinleri (Giriş İzleme, Sistem Sesi Kaydı) uygulama yerine Xcode adına sorar.

### İmza ve izinler

macOS verilen izinleri (Erişilebilirlik, Giriş İzleme, Tam Disk Erişimi) uygulamanın imzasına bağlar. Geçici (ad-hoc) imzayla her yeni derleme macOS için yeni bir uygulamadır ve izinler sıfırlanır.

`kur.sh`, anahtar zincirinde **"MacEverythingApp Local Signing"** adlı bir kod imzalama sertifikası bulursa uygulamayı onunla imzalar; böylece güncellemelerde izinler kalır. Sertifika yoksa geçici imzayla kurar ve uyarır. Böyle bir sertifika Anahtar Zinciri Erişimi → Sertifika Yardımcısı → Sertifika Oluştur (tür: Kod İmzalama) ile oluşturulabilir.

## İzinler

İlk açılışta izin ekranı gelir; daha sonra Ayarlar → Genel → *İzinleri göster ve düzenle* ile açılabilir. Hepsi isteğe bağlıdır; verilmeyen iznin özelliği çalışmaz, gerisi çalışır.
