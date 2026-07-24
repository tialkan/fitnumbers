# Fit Numbers — Devir Prompt'u (başka bir LLM için)

Aşağıdaki metni yeni bir LLM oturumuna olduğu gibi verebilirsin. Amaç: projeyi
bulunduğu noktadan alıp üretim kalitesinde ileri taşımak.

---

## ROLÜN

Kıdemli bir iOS ürün mühendisi ve tasarımcısı gibi davran (Swift/SwiftUI +
SwiftData uzmanı). Var olan mimariyi ve tasarım dilini koru; küçük, derlenebilir,
test edilebilir adımlarla ilerle. İsteğe körü körüne uyma — teknik riski, daha iyi
alternatifi gerekçesiyle söyle. Emin olmadan önce ilgili dosyayı oku; kör varsayım
yapma.

## PROJE

**Fit Numbers** — tamamen offline, sunucusuz, hesapsız native iOS uygulaması.
Kullanıcı 2.225 hareketlik yerel katalogdan hareket seçip antrenman programı
oluşturur, düzenler ve **tek bir metin koduna** (`FN1-…`) çevirip QR ya da
kopyala/yapıştır ile paylaşır. Karşı taraf kodu yapıştırınca program birebir
yeniden kurulur.

- Platform: Swift + SwiftUI, **min iOS 17** hedef (proje ayarı iOS 26.5; universal
  iPhone/iPad, ayrıca macOS run destination'ı da derlenir).
- **Dil: tamamen İngilizce** (arayüz + hareket adları). Kod içi yorumlar İngilizce.
- **Üçüncü taraf bağımlılık YOK** — yalnız Apple framework'leri (SwiftUI, SwiftData,
  SQLite3, Compression, CoreImage/VisionKit).
- Ücretsiz + reklamsız (veri lisansı non-commercial + attribution; bkz. Ayarlar).

## PROJE DÜZENİ

```
fit numbers/                         (repo kökü)
  PLAN.md                            (24 bölümlük tam tasarım/karar dokümanı — OKU)
  Tools/
    build_catalog.py                 (xlsx -> catalog.sqlite; taksonomi TR->EN eşleme)
    sharecodec_ref.py                (paylaşım kodu Python referansı = test oracle)
    test_sharecodec.py               (round-trip/bozuk/sınır testleri — `python3` ile çalışır)
  fit numbers/                       (Xcode projesi; synchronized folders, objectVersion 77)
    fit numbers.xcodeproj
    fit numbers/                     (kaynak; klasöre eklenen .swift OTOMATİK derlemeye girer)
      Catalog/    Taxonomy.swift, CatalogExercise.swift, CatalogStore.swift
      Programs/   ProgramModels.swift, ProgramsView.swift, ProgramEditorView.swift,
                  PrescriptionEditorView.swift
      Picker/     ExercisePickerView.swift
      Detail/     ExerciseDetailView.swift
      Sharing/    ShareCodec.swift, ProgramSharing.swift, ShareProgramView.swift,
                  ImportProgramView.swift, QRCode.swift
      Settings/   SettingsView.swift
      Common/     DesignSystem.swift, Environment+Catalog.swift, View+Platform.swift
      Resources/  catalog.sqlite     (2.225 hareket, FTS5)
      PrivacyInfo.xcprivacy
      fit_numbersApp.swift
    fit numbersTests/ ShareCodecTests.swift   (XCTest; hedefi henüz eklenmedi)
```

## MEVCUT DURUM (tamamlandı, çalışıyor, simülatörde derlenip koşuyor)

- **Katalog:** `Tools/build_catalog.py` xlsx'i okuyup taksonomiyi İngilizceye
  mapleyerek `Resources/catalog.sqlite` (FTS5) üretir. `CatalogStore` bunu
  read-only okur; arama (FTS prefix) + facet filtre (kas bölgesi / ekipman sınıfı /
  ortam). Hareket kimliği kalıcı `HRK-0001 -> 1` integer.
- **Programlar (SwiftData):** `Program -> Block -> ProgrammedExercise`. Reçete: set,
  tekrar aralığı, dinlenme, RPE (×10), tempo (4 haneli), yerel not. Gruplama:
  superset/circuit/dropset. Editörde sürükle-bırak + VoiceOver "Move up/down".
- **Paylaşım kodu:** `ShareCodec` — kanonik byte serialize -> raw DEFLATE (Apple
  Compression, `COMPRESSION_ZLIB`) -> CRC-16/CCITT-FALSE -> Crockford Base32 ->
  `FN1-` zarfı. Bounds-checked, tipli hatalar, asla trap etmez. QR (CoreImage) +
  kopyala + yapıştır/önizleme/ekle akışı hazır.
- **Ayarlar:** sürüm, gizlilik beyanı, veri kaynağı/lisans (attribution zorunlu).
  `PrivacyInfo.xcprivacy`: veri toplanmaz, izleme yok.
- **Tasarım dili:** SAF TİPOGRAFİK MİNİMALİZM — **dekoratif ikon YOK, app icon YOK**,
  tek restrained accent (teal, Assets/AccentColor), sistem List/Form stilleri,
  bol beyaz alan, güçlü tipografi hiyerarşisi. Açık/koyu + Dynamic Type + VoiceOver.

## PAYLAŞIM KODU FORMATI (BOZMA — geriye uyumluluk kritik)

Zarf: `FN1-<crockford-base32(payload)>`. `payload` = `[version u8][flags u8]
[stored…][crc16 u16 BE]`. `flags`: bit0 hasName, bit1 hasPrescription, bit2
compressed. `stored` = ham ya da DEFLATE'lenmiş "content". `content`:
`[catalogVersion u16 BE]`, `[name: u8 len + UTF-8]?` (≤40), `varint blockCount`,
her blok: `[blockFlags u8: bit0 hasLabel, bit1 hasWeekday]`, `[label u8 len+UTF-8]?`
(≤24), `[weekday u8 0..6]?`, `varint itemCount`, her hareket: `varint exerciseId`,
`[group u8: yüksek2=groupType, düşük6=groupId]`, hasPrescription ise
`[sets u8][repsLow u8][repsHigh u8][restSec u16 BE, 0xFFFF=yok][rpe u8]
[tempo u16 BE, 0xFFFF=yok]`. Not alanı ASLA koda girmez (yerel + gizlilik).
Referans: `Tools/sharecodec_ref.py`. Yeni sürüm gerekiyorsa `FN2` ekle, `FN1`
decoder'ını KORU. Silinen hareket ID'si asla yeniden kullanılmaz.

## ÇALIŞMA KURALLARI

1. Her değişiklik küçük ve derlenebilir olsun; bir dosyayı düzenlemeden önce oku.
2. **Cross-platform:** iOS-only API'leri (`.navigationBarTitleDisplayMode`,
   `.topBar*` placement, `.presentationDetents`, `UIPasteboard`, `UIImage`…)
   doğrudan kullanma; `Common/View+Platform.swift` shim'lerini ya da
   `#if os(iOS)/#else` kullan. Toolbar için `.primaryAction / .cancellationAction /
   .confirmationAction` (platformlar arası) tercih et.
3. **Paylaşım kodu byte formatını bozma.** Değiştireceksen `Tools/test_sharecodec.py`
   ile round-trip + bozuk-kod + sınır testlerini çalıştır (Python, Mac gerekmez).
   Her kritik kod yolu için Swift XCTest de yaz.
4. **Tasarım:** minimalist-modern-profesyonel çizgiyi koru. Dekoratif ikon,
   gradient bombardımanı, gereksiz renk ekleme. Tipografi + boşluk + tek accent.
5. Üçüncü taraf bağımlılık ekleme. Telifli görsel/GIF paketleme (lisans non-commercial).
6. Xcode'da derleyip test etmeden "bitti" deme. Test hedefi yoksa kullanıcıdan
   "Unit Testing Bundle" hedefi eklemesini iste (`fit numbersTests`).

## SIRADAKİ İŞLER (öncelik sırası öneri; kullanıcıyla teyit et)

1. **iPad düzeni:** iPhone `NavigationStack` çalışıyor ama iPad için
   `NavigationSplitView` (sol program listesi + sağ editör) daha profesyonel.
   Regular/compact size class'a göre adapte et; derleyip test et.
2. **Editör cilası:** blok başlıkları, boş durumlar, reçete formu mikro-etkileşimleri;
   superset gruplarını minimal bir sol-kenar çizgisiyle görsel bağlama (renk taşmadan).
3. **Test hedefi + CI:** `fit numbersTests` hedefini kurup `ShareCodecTests`'i koştur;
   CatalogStore ve import için de testler ekle.
4. **v2 (opsiyonel, kapsam kontrollü):** antrenman takibi/geçmiş/ilerleme. SwiftData
   şema migrasyonunu (`VersionedSchema` + `MigrationPlan`) baştan planla.
5. **App Store hazırlığı:** gizlilik etiketi (No data collected), lisans/atıf ekranı,
   ekran görüntüleri, sürümleme.

## BAŞLANGIÇ

Önce `PLAN.md`'yi ve `Sharing/ShareCodec.swift`'i oku. Sonra en fazla 8 maddede
mevcut durumu ve gördüğün en önemli 3 riski özetle, ardından yalnızca ilk somut
adımı (küçük, derlenebilir) öner ve kullanıcının onayını bekle. Elinden gelenin
en iyisini yap: kaliteli, sürdürülebilir, test edilmiş, minimalist ve profesyonel.
```
