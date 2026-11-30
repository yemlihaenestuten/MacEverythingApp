<a id="top"></a>

<div align="center">

<img src="docs/images/icon.png" width="128" height="128" alt="MacEverythingApp icon">

# MacEverythingApp

**Mac'iniz için menü çubuğu ve çentik araç kutusu. Ücretsiz ve açık kaynak.**<br>**A menu bar and notch toolbox for your Mac. Free and open source.**

Sistem durumu, pano geçmişi, dosya rafı, fan kontrolü, pencere yerleştirme ve daha fazlası tek uygulamada.<br>
System stats, clipboard history, a file shelf, fan control, window layouts and more in one app.

[![download](https://img.shields.io/github/v/release/yemlihaenestuten/MacEverythingApp?label=download&color=2ea043)](https://github.com/yemlihaenestuten/MacEverythingApp/releases/latest/download/MacEverythingApp.zip) ![platform](https://img.shields.io/badge/macOS-27%2B-black) ![chip](https://img.shields.io/badge/Apple%20silicon-555) ![languages](https://img.shields.io/badge/languages-T%C3%BCrk%C3%A7e%20%C2%B7%20English-8a63d2) ![network](https://img.shields.io/badge/network-none-0a7ea4) [![license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/images/notch_en.png" alt="MacEverythingApp notch panel" width="760">

**[⬇️ İndir / Download](https://github.com/yemlihaenestuten/MacEverythingApp/releases/latest/download/MacEverythingApp.zip)**

[Türkçe](#tr) · [English](#en)

</div>

---

<a id="tr"></a>

## Türkçe

**Mac'iniz için menü çubuğu ve çentik araç kutusu. Ücretsiz ve açık kaynak.**

MacEverythingApp menü çubuğunda yaşayan küçük bir uygulamadır. Sistemin durumunu menü çubuğunda gösterir, ekranın üstündeki çentiğe (çentiksiz Mac'lerde menü çubuğunun ortasına) bir panel ekler ve günlük işler için bir avuç araç sunar. İnternete hiç bağlanmaz; her şey Mac'inizde kalır.

**[⬇️ İndir](https://github.com/yemlihaenestuten/MacEverythingApp/releases/latest/download/MacEverythingApp.zip)**

### Özellikler

| | |
|---|---|
| **Menü çubuğu** | CPU, RAM, sıcaklık, pil süresi (şarj olurken dolmasına kalan süre), boş disk alanı |
| **Menü** | CPU, RAM, disk ve pil göstergeleri; ağ hızı, pil sağlığı ve güç tüketimi |
| **Çentik paneli** | Çentiğin üzerine gelince açılır: sistem özeti, pano geçmişi, dosya rafı ve hızlı düğmeler |
| **Pano geçmişi** | Metin, bağlantı, dosya ve görsel. Tıklayınca panoya kopyalar, ⌘V ile istediğiniz yere yapıştırırsınız |
| **Dosya rafı** | Dosyaları çentiğe bırakın, sonra istediğiniz yere sürükleyin. Raf yeniden başlatmada da hatırlanır; uygulama dosyalarınızı hiçbir zaman silmez |
| **Fan** | Otomatik / Tam güç. İsteğe bağlı yardımcıyla her seferinde parola sorulmaz |
| **Uyanık tut** | 30 dk, 1 sa, 2 sa, süresiz ya da istediğiniz süre |
| **Ekranı kapat** | Hemen ya da zamanlanmış |
| **Pencere yerleştirme** | Sol, sağ, üst, alt yarım; ekranı kapla, tam ekran, ortala. Her birine kısayol atanabilir |
| **Finder kısayolları** | Return ile aç, F2 ile yeniden adlandır, Ctrl+C/V/X/Z, Backspace ile Çöp Sepeti'ne taşı |
| **Temizlik modu** | Klavyeyi ve trackpad'i silerken seçilen süre boyunca kilitler. Acil çıkış: Esc'ye 5 saniye basılı tutun |
| **Ses karıştırıcısı** | Uygulama başına ses düzeyi ve susturma |
| **Temizleyici** | Önbellek ve günlük klasörlerini Çöp Sepeti'ne taşır. macOS'un kendi servislerinin önbelleklerine (Apple hesabı, iCloud) dokunmaz |
| **Dil** | Türkçe ve İngilizce. Sistem diline göre seçilir, Ayarlar'dan değiştirilebilir |

### Ekran görüntüleri

<table>
<tr>
<td align="center"><img src="docs/images/menu_tr.png" width="300" alt="Menü"><br>Menü</td>
<td align="center"><img src="docs/images/notch_tr.png" width="520" alt="Çentik paneli"><br>Çentik paneli</td>
</tr>
<tr>
<td align="center"><img src="docs/images/cleaner_tr.png" width="300" alt="Temizleyici"><br>Temizleyici</td>
<td align="center"><img src="docs/images/settings_window_tr.png" width="420" alt="Pencere kısayolları"><br>Ayarlar · pencere kısayolları</td>
</tr>
</table>

### Kurulum

1. **[MacEverythingApp.zip](https://github.com/yemlihaenestuten/MacEverythingApp/releases/latest/download/MacEverythingApp.zip)** dosyasını indirip açın.
2. `MacEverythingApp.app`'i **Uygulamalar** klasörüne taşıyın.
3. Uygulama Apple tarafından onaylanmış (notarize) değildir. İlk açılışta macOS uyarı verirse **Sistem Ayarları → Gizlilik ve Güvenlik**'te en alttaki **"Yine de Aç"** düğmesine basın.
4. Açılan izin ekranından istediğiniz izinleri verin.

**Kaynaktan derlemek için** (Xcode 27 gerekir):

```bash
./kur.sh
```

Betik temiz bir Release derlemesi yapar, imzalar, `/Applications`'a kurar ve açar.

### İzinler

Hepsi isteğe bağlıdır; vermediğiniz iznin özelliği çalışmaz, gerisi çalışır.

| İzin | Ne için |
|---|---|
| Erişilebilirlik | Pencere yerleştirme, Finder kısayolları, temizlik modu |
| Giriş İzleme | Finder kısayolları, temizlik modu |
| Sistem Sesi Kaydı | Uygulama başına ses. Ses kaydedilmez |
| Tam Disk Erişimi | Temizleyicinin Çöp Sepeti'ni boşaltabilmesi |

macOS izinleri uygulamanın imzasına bağlar. `kur.sh`, anahtar zincirinde **"MacEverythingApp Local Signing"** adlı bir kod imzalama sertifikası varsa uygulamayı onunla imzalar; böylece güncellemelerde izinler kalır. Sertifika Anahtar Zinciri Erişimi → Sertifika Yardımcısı → Sertifika Oluştur (tür: Kod İmzalama) ile oluşturulabilir.

### Gizlilik

Uygulama internete hiç bağlanmaz, veri toplamaz ve hiçbir yere göndermez. Pano geçmişi `~/Library/Application Support/MacEverythingApp` klasöründe, raftaki dosyaların listesi uygulama ayarlarında; ikisi de yalnızca Mac'inizde saklanır. Parola yöneticilerinin "gizli" olarak işaretlediği kopyalamalar geçmişe alınmaz.

### Bilinen sınırlar

- macOS 27 ve üzeri ile Apple silicon (M serisi) bir Mac gerekir.
- Uygulama App Sandbox dışında çalışır (SMC, erişilebilirlik ve olay yakalama için gerekli); bu yüzden App Store'da değildir.
- Fanı olmayan Mac'lerde (ör. MacBook Air) fan bölümü "fan yok" der.

### Lisans

MIT. Ayrıntılar: [LICENSE](LICENSE). SMC kodunun bir kısmı [Stats](https://github.com/exelban/stats) projesinden uyarlanmıştır: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

[↑ Başa dön](#top)

---

<a id="en"></a>

## English

**A menu bar and notch toolbox for your Mac. Free and open source.**

MacEverythingApp is a small app that lives in your menu bar. It shows system stats in the menu bar, adds a panel to the notch at the top of the screen (the middle of the menu bar on Macs without a notch) and brings a handful of everyday tools. It never connects to the internet; everything stays on your Mac.

**[⬇️ Download](https://github.com/yemlihaenestuten/MacEverythingApp/releases/latest/download/MacEverythingApp.zip)**

### Features

| | |
|---|---|
| **Menu bar** | CPU, RAM, temperature, battery time (time to full while charging), free disk space |
| **Menu** | CPU, RAM, disk and battery gauges; network speed, battery health and power draw |
| **Notch panel** | Opens when you hover the notch: system summary, clipboard history, file shelf and quick buttons |
| **Clipboard history** | Text, links, files and images. Click to copy, then paste anywhere with ⌘V |
| **File shelf** | Drop files on the notch, drag them wherever you need later. The shelf survives restarts; the app never deletes your files |
| **Fan** | Auto / Full speed. An optional helper avoids the password prompt every time |
| **Keep awake** | 30 min, 1 h, 2 h, indefinitely or a custom time |
| **Display off** | Right now or on a schedule |
| **Window layouts** | Left, right, top and bottom half; fill screen, full screen, center. Each can have a shortcut |
| **Finder shortcuts** | Return opens, F2 renames, Ctrl+C/V/X/Z, Backspace moves to Trash |
| **Cleaning mode** | Locks the keyboard and trackpad for a set time so you can wipe them. Emergency exit: hold Esc for 5 seconds |
| **Sound mixer** | Per-app volume and mute |
| **Cleaner** | Moves cache and log folders to the Trash. Never touches macOS's own service caches (Apple Account, iCloud) |
| **Language** | Turkish and English. Follows your system language; can be changed in Settings |

### Screenshots

<table>
<tr>
<td align="center"><img src="docs/images/menu_en.png" width="300" alt="Menu"><br>Menu</td>
<td align="center"><img src="docs/images/notch_en.png" width="520" alt="Notch panel"><br>Notch panel</td>
</tr>
<tr>
<td align="center"><img src="docs/images/cleaner_en.png" width="300" alt="Cleaner"><br>Cleaner</td>
<td align="center"><img src="docs/images/settings_window_en.png" width="420" alt="Window shortcuts"><br>Settings · window shortcuts</td>
</tr>
</table>

### Installation

1. Download and unzip **[MacEverythingApp.zip](https://github.com/yemlihaenestuten/MacEverythingApp/releases/latest/download/MacEverythingApp.zip)**.
2. Move `MacEverythingApp.app` to your **Applications** folder.
3. The app is not notarized by Apple. If macOS warns you on first launch, go to **System Settings → Privacy & Security** and click **"Open Anyway"** at the bottom.
4. Grant the permissions you want on the permissions screen that opens.

**To build from source** (requires Xcode 27):

```bash
./kur.sh
```

The script makes a clean Release build, signs it, installs it to `/Applications` and opens it.

### Permissions

All optional: a feature whose permission you skip won't work, everything else will.

| Permission | Used for |
|---|---|
| Accessibility | Window layouts, Finder shortcuts, cleaning mode |
| Input Monitoring | Finder shortcuts, cleaning mode |
| System Audio Recording | Per-app volume. Nothing is recorded |
| Full Disk Access | Lets the cleaner empty the Trash |

macOS ties permissions to the app's signature. If your keychain has a code-signing certificate named **"MacEverythingApp Local Signing"**, `kur.sh` signs the app with it, so permissions survive updates. You can create one in Keychain Access → Certificate Assistant → Create a Certificate (type: Code Signing).

### Privacy

The app never connects to the internet, collects no data and sends nothing anywhere. Clipboard history is kept in `~/Library/Application Support/MacEverythingApp` and the shelf's file list in the app's preferences; both stay on your Mac. Copies that password managers mark as concealed are never saved.

### Known limits

- Requires macOS 27 or later on an Apple silicon (M-series) Mac.
- The app runs outside the App Sandbox (needed for SMC, accessibility and event taps), so it is not on the App Store.
- On Macs without a fan (e.g. MacBook Air) the fan section says there is no fan.

### License

MIT. See [LICENSE](LICENSE). Part of the SMC code is adapted from [Stats](https://github.com/exelban/stats): [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

[↑ Back to top](#top)
