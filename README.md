# PDF Yazıcı

Resimli (taranmış) eski PDF kitaplarda, sayfadaki yazının **üstüne beyaz kutu koyup kendi yazını yazmanı** sağlayan Android uygulaması.

Xodo gibi uygulamalarda her kelime için ayrı kutu eklemen gerekir. Bu uygulamada sayfada **bir kez dokunursun, sonra klavyeyle yazarsın**: yazdıkça beyaz kutu ve harfler sayfada ilerler, satır sonuna gelince kendiliğinden alt satıra geçer. Kitabı okuyup yazmak için yapıldı.

---

## 1. Uygulamayı nasıl kullanırsın?

1. Sağ üstteki **klasör** simgesine bas, PDF'i seç. (Büyük kitapta sayfalar sayılırken biraz bekle.)
2. Sayfada, yazmaya başlayacağın satırın **başına dokun**. Kırmızı çizgi (imleç) çıkar.
3. En alttaki kutuya yaz. Yazdıkların hemen sayfada beyaz kutu üstünde görünür.
4. Yazarken sayfa gerekirse kendiliğinden kayar. İki parmakla yakınlaştırıp uzaklaştırabilir, tek parmakla sayfayı kaydırabilirsin.
5. Sonraki sayfa için alttaki **ok** düğmelerini kullan. Ortadaki sayıya basarak istediğin sayfaya atlarsın.
6. Bitince sağ üstteki **kaydet** simgesine bas.

### Alt çubuktaki düğmeler

| Düğme | Ne yapar |
|---|---|
| ‹ › | Önceki / sonraki sayfa |
| Sayfa sayısı (ör. 3 / 120) | Basınca "sayfaya git" açılır |
| Bükülü ok | Aynı hizadan **yeni paragraf** başlatır (altına) |
| Çöp kutusu | Şu an yazdığın paragrafı siler |
| Ayar (tune) simgesi | Yazı boyutu, satır aralığı, sağ sınır, yazı tipi, kutu rengi, konum |

### Ayarlar (tune simgesi)

* **Yazı boyutu / Satır aralığı:** Orijinal yazıya uydur. Değiştirince yazdığın paragraf anında değişir.
* **Sağ sınır:** Mavi dikey çizgi, satırın biteceği yeri gösterir. Kaydırınca çizgi oynar, satır sonları buna göre değişir.
* **Yazı tipi:** Kitap (serif) veya düz (sans).
* **Kutu:** Beyaz, krem (sararmış kâğıt için) veya Yok.
* **Konum okları:** Yazıyı 1'er birim oynatır, basılı tutarsan hızlı gider. Tam oturtmak için kullan.

### İpuçları

* Kırmızı çizgi sol sınır, mavi çizgi sağ sınırdır. Bunları orijinal yazının kenarlarına denk getir.
* Klavyede **Enter** bastığında yeni satır olur (kitaptaki satır sonunu aynen yapmak istersen). Basmazsan satırlar otomatik bölünür.
* Yazdığın bir paragrafı düzeltmek için üstüne dokunman yeterli.
* **Çalışman otomatik kaydedilir.** Uygulamayı kapatsan bile aynı PDF'i tekrar açınca yazdıkların geri gelir. (Aynı dosya adı ve boyutu olmalı.)
* Kaydederken iki seçenek var: **Tüm kitap** (bütün sayfalar) veya **Sadece yazdıklarım** (sadece yazı eklediğin sayfalar).
* Yazılar PDF'e **gerçek yazı** olarak girer; yani yeni PDF'te metni seçip kopyalayabilirsin.

### Bilmen gerekenler

* Yeni PDF'in sayfa resimleri yeniden oluşturulur ve JPEG olarak kaydedilir. Bu yüzden dosya boyutu eskisinden farklı olur. "Küçük dosya / Orta / Yüksek" kalitesini kaydederken seçersin.
* Kaydetme uzun kitaplarda dakikalar sürebilir (sayfa sayısına bağlı). Ekranda ilerleme çubuğu görünür.
* Türkçe, Rusça, Yunanca gibi harfler desteklenir (DejaVu yazı tipi kullanılır).
* Sadece Android'de çalışır (Android 9 dahil).

---

## 2. APK'yı GitHub'da nasıl derlersin? (adım adım)

APK, Android'e yüklenen uygulama dosyasıdır. GitHub bunu senin yerine bulutta derler.

1. https://github.com adresinde yeni bir **repository** (depo) aç. Adı istediğin gibi olabilir.
2. Bu zip'in **içindekileri** (zip'in kendisini değil) depoya yükle: **Add file → Upload files**. Şu klasör ve dosyalar depoda en üstte durmalı:
   `lib/`, `assets/`, `.github/`, `pubspec.yaml`, `README.md`, `.gitignore`
   > Önemli: `.github` klasörü gizli sayılır. Telefondan yüklerken görünmüyorsa dosya yöneticisinde "gizli dosyaları göster"i aç. Bu klasör olmazsa derleme **başlamaz**.
3. **Commit changes** düğmesine bas. Derleme kendiliğinden başlar.
4. Depoda üstteki **Actions** sekmesine gir. "APK derle" işi çalışıyor olacak (yaklaşık 5-10 dakika).
5. Yeşil tik çıkınca o işe tıkla, en alttaki **Artifacts** bölümünden `pdf-yazici-apk` dosyasını indir. İçinden `app-release.apk` çıkar.
6. APK'yı telefona at ve aç. "Bilinmeyen kaynaklardan yükleme"ye izin vermen istenirse izin ver.

Otomatik başlamazsa: Actions → "APK derle" → **Run workflow**.

### Derleme hata verirse

* Actions'ta kırmızı çarpıya tıkla, hatalı adımı aç ve **hata yazısını olduğu gibi** bana gönder.
* En sık sebep: `.github/workflows/build.yml` dosyasının depoya yüklenmemesi.

---

## 3. Dosyalar ne işe yarar?

| Dosya | Görevi |
|---|---|
| `lib/main.dart` | Uygulamanın bütün kodu |
| `pubspec.yaml` | Uygulamanın kullandığı hazır parçaların (kütüphanelerin) listesi |
| `assets/fonts/` | Yazı tipleri (DejaVu, serbest lisanslı) |
| `.github/workflows/build.yml` | GitHub'a "APK'yı şöyle derle" tarifi. Android klasörünü kendisi oluşturur, o yüzden depoda yok. |

Kullanılan hazır parçalar: `printing` (PDF sayfasını resme çevirir), `pdf` (yeni PDF yazar), `file_picker` (dosya seçme/kaydetme), `image` (JPEG yapma), `path_provider` (çalışmanı saklama).

Bu uygulama internet kullanmaz, hiçbir izin istemez.
