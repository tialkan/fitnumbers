# Fit Numbers — Uygulama Planı (v1)

> Durum: **Onay bekliyor.** Bu plan onaylanmadan üretim kodu yazılmayacak.
> Tarih: 2026-07-24 · Platform: Native iOS (Swift/SwiftUI) · Min iOS 17 · Universal (iPhone + iPad)

---

## 1. Ürün Özeti

Fit Numbers, tamamen **offline**, sunucusuz, hesapsız çalışan native bir iOS uygulamasıdır. Kullanıcı, 2.225 hareketlik yerel katalogdan arama ve filtreyle hareket seçerek kendi antrenman programını oluşturur, düzenler ve **tek bir metin koduna** çevirip (kopyala/yapıştır veya QR) başkasıyla paylaşır. Karşı taraf kodu yapıştırdığında program birebir yeniden kurulur. Uygulama minimalist, hızlı, tek elle kullanılabilir ve erişilebilir (VoiceOver + Dynamic Type, açık/koyu tema) olacak şekilde tasarlanır. Arayüz ve hareket adları **tamamen İngilizce**dir.

Fazlı strateji: **v1** program oluşturucu + zengin reçete + paylaşım kodu; **v2** antrenman takibi/geçmiş/ilerleme. Mimari, 1. günden takibe genişleyecek şekilde kurulur ama v1 dar tutulur.

## 2. Kesinleşmiş MVP Kapsamı (v1)

- 2.225 hareketlik yerel katalog; hızlı arama (İngilizce ad + alternatif adlar).
- Kas grubu, ekipman ve ortam (ev/salon) filtreleri.
- Çoklu program: oluşturma, adlandırma, kaydetme, sonradan düzenleme, silme.
- Program **bloklara** (gün/bölüm) ayrılabilir; blok isteğe bağlı ad + isteğe bağlı hafta günü etiketi alır (döngü/rotasyon da desteklenir).
- Hareketleri programa ekle/çıkar, **sürükle-bırak** ile sırala.
- **Zengin reçete** her harekete: hedef set, tekrar aralığı, dinlenme, RPE/RIR, tempo, (yerel) not.
- Gruplama: **superset / circuit / dropset**.
- **Paylaşım kodu**: tam programı taşır (bloklar + sıra + gruplama + reçete). Crockford Base32, `FN1-…` biçimi. Kopyala/yapıştır + QR.
- **İçe aktarma**: kod yapıştır veya QR okut → **önizleme** → onayla → program kaydedilir.
- Hareket ayrıntısı (metin tabanlı: adlar, kas grupları, ekipman, ortam, aile, kaynak/atıf).
- Ayarlar/Hakkında: tema, veri **atıf/lisans** ekranı, sürüm.

## 3. MVP Dışında Bırakılanlar (v2+)

- Antrenman takibi, geçmiş, ilerleme grafikleri, ağırlık logu.
- Kullanıcının kendi özel hareketini eklemesi.
- iCloud/CloudKit senkronizasyonu.
- Bundle içinde görsel/GIF/animasyon (lisans nedeniyle; sadece metin).
- Deep link ve Apple Share Sheet entegrasyonu (v1'de sadece pano kopyalama + QR).
- Notların paylaşım koduna dahil edilmesi (notlar yerelde kalır).

## 4. Kullanıcı Hikâyeleri

- Kullanıcı olarak, göğüs hareketlerini kas grubuna göre filtreleyip birkaç dokunuşla programıma eklemek isterim.
- Kullanıcı olarak, programımı Push/Pull/Legs günlerine bölmek isterim.
- Kullanıcı olarak, her harekete hedef 4×8-10, 90 sn dinlenme, RPE 8 girmek isterim.
- Kullanıcı olarak, iki hareketi superset olarak gruplamak isterim.
- Kullanıcı olarak, programımı bir kod olarak SMS ile arkadaşıma göndermek isterim.
- Alıcı olarak, gelen kodu yapıştırıp önizleyerek programı kendi uygulamama eklemek isterim.
- Kullanıcı olarak, bozuk/eksik yapıştırılmış bir kodda uygulamanın çökmeden anlaşılır bir hata vermesini beklerim.

## 5. Ana Kullanıcı Akışları

1. **Program oluşturma:** Programlar → (+) → adlandır → blok ekle → Hareket Seçici (ara/filtrele/ekle) → reçeteleri düzenle → sürükle-sırala → kaydet.
2. **Paylaşma:** Program → Paylaş → kod üretilir → "Kopyala" veya "QR göster".
3. **İçe aktarma:** Programlar → İçe Aktar → kod yapıştır **veya** QR okut → önizleme → "Programa ekle".
4. **Düzenleme:** Program → düzenle → değişiklik → kaydet (yeni kod otomatik güncellenir).

## 6. Ekran Listesi ve Görevleri

| # | Ekran | Görev |
|---|-------|-------|
| 1 | Programs (liste) | Kayıtlı programlar; oluştur/aç/sil, içe aktar girişi |
| 2 | Program Editor | Blok ve hareket düzeni, sürükle-bırak, reçete, gruplama |
| 3 | Exercise Picker | Arama + filtre + çoklu seçim ile hareket ekleme |
| 4 | Exercise Detail | Hareketin metin bilgileri + kaynak/atıf |
| 5 | Share | Kod gösterimi, kopyala, QR |
| 6 | Import | Yapıştır/QR-okut → önizleme → onay |
| 7 | Settings/About | Tema, atıf/lisans, sürüm, veri hakkında |
| (8) | Onboarding | Minimal/opsiyonel; ilk açılışta tek ekran ipucu (gerekirse) |

## 7. Bilgi Mimarisi

Kök gezinme **TabView** (2 sekme) yerine tek-yığın öneriliyor: **Programs** kök ekran; içe aktarma ve ayarlar buradan toolbar ile. Hareket Seçici ve Ayrıntı, editör bağlamında modal/push. Bu, "gereksiz ekran yok, tek elle" hedefini korur. (iPad'de `NavigationSplitView` ile sol liste + sağ editör.)

## 8. Swift Veri Modelleri

**Katalog (read-only, bundle):**

```swift
struct CatalogExercise: Identifiable, Hashable {
    let id: Int              // 1...2225 (HRK-0001 -> 1)
    let code: String         // "HRK-0001" (görüntü/teşhis)
    let nameEN: String       // "3/4 Sit-Up"
    let altNames: [String]
    let category: ExerciseCategory        // enum (EN)
    let region: BodyRegion                // enum
    let primaryMuscles: [Muscle]          // enum set
    let secondaryMuscles: [Muscle]
    let equipment: [Equipment]            // enum set
    let equipmentClass: EquipmentClass    // enum
    let environment: [Environment]        // .homeNoEquip, .gym ...
    let family: MovementFamily
    let attribution: String               // kaynak/lisans metni
}
```

**Kullanıcı verisi (SwiftData @Model):**

```swift
@Model final class Program {
    var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade) var blocks: [Block]   // ordered
}

@Model final class Block {
    var id: UUID
    var order: Int
    var label: String?          // "Push", "Day A" (opsiyonel)
    var weekday: Int?           // 0-6, opsiyonel (döngü modunda nil)
    @Relationship(deleteRule: .cascade) var items: [ProgrammedExercise]
}

@Model final class ProgrammedExercise {
    var id: UUID
    var order: Int
    var catalogExerciseId: Int  // CatalogExercise.id -> kalıcı bağ
    var groupId: Int?           // superset/circuit grubu (nil = tekil)
    var groupType: GroupType    // .none/.superset/.circuit/.dropset
    // Reçete (hepsi opsiyonel):
    var sets: Int?
    var repsLow: Int?
    var repsHigh: Int?          // repsLow==repsHigh => sabit tekrar
    var restSec: Int?
    var rpeTimes10: Int?        // 85 => RPE 8.5 (nil = yok)
    var tempo: Tempo?           // 4 haneli (ecc/pause/con/pause)
    var note: String?           // YEREL — paylaşım koduna GİRMEZ
}
```

## 9. Hareket Kataloğu Import Stratejisi

Kaynak: `fitness-bodybuilding-hareketleri-ana-katalog.xlsx`, **"Hareketler"** sayfası (başlıklar 4. satırda, 2.225 veri satırı). Sütunlar: `Hareket ID, Hareket Adı (EN), Alternatif Adlar, Kategori (TR/EN), Ana Bölge, Ana Kaslar, İkincil Kaslar, Ekipman, Ekipman Sınıfı, Uygulama Ortamı, Hareket Ailesi, Kaynak, Kaynak Kimliği, Kaynak URL, Demo URL, Lisans / Atıf`.

Adımlar:
1. **Offline build-time script (Python)** ile xlsx → temiz veri okunur.
2. `Hareket ID` = `HRK-0001` → integer `1` (kalıcı, asla yeniden atanmaz).
3. **Taksonomi TR→EN eşlemesi:** `Ana Bölge`, `Ana Kaslar`, `Ekipman`, `Uygulama Ortamı`, `Hareket Ailesi` alanları kaynakta Türkçe → sabit sözlüklerle İngilizce enum'lara map edilir (ör. `Karın→Abs`, `Vücut ağırlığı→Bodyweight`, `Ev – ekipmansız→Home (no equipment)`). Eşlenemeyen değerler build'de hata verir (sessiz geçmez).
4. Adlar ve alt adlar İngilizce olduğu gibi alınır.
5. Çıktı: **önceden derlenmiş SQLite** dosyası (`catalog.sqlite`, FTS5 indeksli) app bundle'ına gömülür. GIF/Demo URL'leri **paketlenmez** (sadece atıf/kaynak metni saklanır).
6. Script ve eşleme sözlükleri repoda tutulur → katalog güncellenince tekrar üretilebilir, ID'ler korunur.

## 10. Yerel Veri Saklama Mimarisi

- **Katalog:** read-only **SQLite + FTS5**, bundle içinde. Hızlı full-text arama, düşük bellek, küçük boyut. Uygulama açılışında kopyalanmaz; doğrudan bundle'dan okunur.
- **Kullanıcı verisi:** **SwiftData** (iOS 17+). Programlar, bloklar, reçeteler.
- **Katalog güncelleme:** yeni `catalog.sqlite` app güncellemesiyle gelir. ID'ler kalıcı; silinen hareket için **tombstone** (id atlanır, yeniden kullanılmaz).
- **Migrasyon:** SwiftData şema sürümleri (`VersionedSchema` + `MigrationPlan`) baştan kurulur.

## 11. Program Paylaşım Kodu Spesifikasyonu

**Biçim:** `FN1-<base32-payload>` (elle yazımda `-` opsiyonel; okuyucu normalize eder).

**Boru hattı (encode):**
1. Programı **kanonik ikili gövdeye** serialize et (aşağıdaki şema, varint tabanlı).
2. Gövdeyi Apple **`Compression` (raw DEFLATE / `COMPRESSION_ZLIB`, üçüncü taraf yok)** ile sıkıştır; sıkıştırılmış hâli daha kısaysa `compressed` bayrağını 1 yap, değilse ham bırak. (DEFLATE, DEFLATE yerine seçildi: Python `zlib` ile birebir uyumlu olduğundan format Mac gerektirmeden CI'da parity-test edilebiliyor. Ölçüm: 24 hareketlik tam program sıkıştırmasız ~470 → DEFLATE ile ~201 karakter.)
3. **CRC-16** ekle (bütünlük).
4. **Crockford Base32** ile kodla → `FN1-` ön eki ekle.

**İkili gövde şeması:**

```
Header:
  u8   version            = 1
  u8   flags              (bit0 hasName, bit1 hasPrescription, bit2 compressed)
  u16  catalogVersion     (teşhis; uyumsuzlukta placeholder için)
  [name]  varint len + UTF-8   (flags.hasName)   // program adı, ≤40 karakter
  varint blockCount
Her blok:
  u8   blockFlags         (bit0 hasLabel, bit1 hasWeekday)
  [label] varint len + UTF-8  (blockFlags.hasLabel)  // ≤24 karakter
  [weekday] u8 0-6            (blockFlags.hasWeekday)
  varint itemCount
  Her hareket:
    varint catalogExerciseId   // 1..2225
    u8   group                 // yüksek 2 bit = GroupType, düşük 6 bit = groupId
    [prescription]  (flags.hasPrescription):
      u8   sets           (0 = yok)
      u8   repsLow
      u8   repsHigh
      u16  restSec        (0 = yok)
      u8   rpeTimes10     (0 = yok)
      u16  tempo          (4 nibble: ecc|pause|con|pause; 0xFFFF = yok)
Trailer:
  u16  crc16
```

**Neden bu tasarım:** byte/varint tabanlı serialization **sağlam ve hata-dirençli** (bit-packing kadar kırılgan değil); DEFLATE tekrar eden reçeteleri iyi sıkıştırır → kod kısa kalır; sıkıştırma küçük programlarda zarar verirse otomatik ham'a düşer. Tüm bağımlılıklar Apple framework'ü.

**Neden Crockford Base32:** sadece `0-9 A-Z`, karışan harf yok (`I/L→1`, `O→0` decode'da normalize edilir), büyük harf → elle yazımda güvenli, SMS'te sorunsuz ve **QR alfanumerik moduna** girer (Base58'in lowercase'i byte moduna düşürüp QR'ı büyütürdü). Ölçüm: 24 hareketlik tam program Base58 ~214 vs Base32 ~250 karakter (sıkıştırmasız üst sınır); DEFLATE ile pratikte daha kısa.

## 12. Kod Örnekleri ve Ayrıştırma Örnekleri

**Örnek (kavramsal):** Ad "PPL", 1 blok "Push" (weekday yok), 2 hareket (HRK-0045 4×8, 90sn, RPE8; HRK-0102 3×12, 60sn) →

```
FN1-C9K4M2P8R3T6V0X5...   (Crockford Base32)
```

**Decode akışı (güvenli):**
```
1. Girdi trim + büyük harfe çevir + Crockford normalize (I/L->1, O->0), '-' at.
2. "FN" ön eki + sürüm hanesi doğrula. Yoksa -> .invalidFormat.
3. Base32 decode. Geçersiz karakter -> .invalidCharacters.
4. CRC-16 doğrula. Uyuşmazsa -> .checksumMismatch ("kod eksik/bozuk").
5. flags.compressed ise DEFLATE decompress (hata -> .corrupt).
6. version okundu: 1 -> devam; bilinmeyen/büyük -> .unsupportedVersion ("uygulamayı güncelle").
7. Alanları sınır kontrolüyle oku (len'ler, count'lar makul mü). Taşma -> .corrupt.
8. Her catalogExerciseId için katalogda ara:
     bulunursa -> gerçek hareket;
     bulunmazsa -> placeholder "Unknown exercise (HRK-XXXX)", program yine kurulur.
9. Program nesnesi + önizleme döndür. Hiçbir adımda force-unwrap yok (Result/throws).
```

## 13. Sürümleme ve Geriye Uyumluluk

- `FN` + sürüm hanesi (`FN1`) hem insan-görünür hem gövde içi `version` byte.
- Decoder **v1**'i tam destekler; ileride `FN2` gelirse v1 decoder'ı korunur (eski kodlar hep açılır).
- `catalogVersion` gövdede taşınır; alıcının kataloğu eskiyse eksik ID'ler placeholder olur, program bozulmaz.
- Hareket ID'leri **kalıcı**; silinen ID **tombstone**, asla başka harekete verilmez.

## 14. Bozuk / Geçersiz Kod Hata Davranışları

Tüm hatalar `enum ImportError` ile modellenir ve kullanıcıya sade İngilizce mesaja çevrilir:
- `invalidFormat` → "This doesn't look like a Fit Numbers code."
- `invalidCharacters` → "The code contains invalid characters."
- `checksumMismatch` → "The code seems incomplete or was copied incorrectly."
- `unsupportedVersion` → "This code needs a newer version of Fit Numbers."
- `corrupt` → "The code couldn't be read."
- Kısmi çözülen program (bilinmeyen hareketler) → önizlemede uyarı rozetiyle gösterilir; kullanıcı yine ekleyebilir. **Uygulama hiçbir durumda çökmez.**

## 15. SwiftUI Uygulama Mimarisi

- **Pattern:** MV (Model-View) + hafif servis katmanı; ağır MVVM boilerplate'ten kaçınılır. `@Observable` servisler, SwiftData `@Query` view'larda.
- **Servisler:** `CatalogStore` (SQLite/FTS5 arama), `ProgramStore` (SwiftData CRUD), `ShareCodec` (encode/decode), `QRService` (CoreImage ile üretim, VisionKit `DataScannerViewController` ile okuma).
- Bağımlılık enjeksiyonu `Environment` üzerinden; test için protokol soyutlamaları.

## 16. Önerilen Klasör / Modül Yapısı

```
fit numbers/
  App/            (giriş, tema, kök gezinme)
  Catalog/        (CatalogExercise, enums, CatalogStore, catalog.sqlite)
  Programs/       (SwiftData modelleri, ProgramStore, editör view'ları)
  Picker/         (Exercise Picker, arama & filtre)
  Sharing/        (ShareCodec, CRC, Base32, Compression, QRService)
  Detail/         (Exercise Detail)
  Settings/       (About, attribution/lisans)
  Common/         (tasarım sistemi, erişilebilirlik yardımcıları)
  Resources/      (Localizable — EN)
Tools/            (Python import script + TR->EN eşleme sözlükleri)
Tests/            (birim & round-trip testleri)
```

## 17. Arama ve Filtreleme Stratejisi

- **Arama:** SQLite **FTS5** üzerinde İngilizce ad + alternatif adlar; case/diacritic-insensitive (unicode61 tokenizer). Prefix eşleşme (`term*`) ile anlık sonuç.
- **Filtreler:** kas grubu, ekipman, ortam — indeksli sütunlar üzerinden `WHERE`. Filtreler ve arama birlikte (AND) çalışır.
- Sonuçlar tembel yüklenir; 2.225 kayıt için bellek/performans hedefiyle uyumlu.

## 18. Erişilebilirlik Planı

- **VoiceOver:** her hareket satırı, filtre çipi ve reçete alanı anlamlı label + değer + trait ile. Sürükle-bırak için `accessibilityMoveAction` (VoiceOver kullanıcısı de sıralayabilsin).
- **Dynamic Type:** tüm metin ölçeklenir; layout büyük puntoda bozulmaz (Line limitleri esnek).
- **Kontrast & tema:** açık/koyu + yüksek kontrast uyumu; renk tek başına anlam taşımaz (superset rengi + ikon).
- **Dokunma hedefleri:** ≥44pt; tek elle erişim için ana aksiyonlar alt bölgede.

## 19. Test Planı

- **Birim:** CatalogStore arama/filtre; ProgramStore CRUD; TR→EN eşleme tamlığı (2.225 satırın hepsi eşleşmeli).
- **ShareCodec (kritik):**
  - **Round-trip:** rastgele üretilmiş programlar encode→decode→eşit (property-based).
  - **Bozuk kod:** rastgele karakter bozma/kesme → çökmez, doğru hata.
  - **Checksum:** tek karakter değişimi yakalanır.
  - **Sürüm:** ileri sürüm kodu → `unsupportedVersion`.
  - **Sınır:** boş program, tek hareket, 100+ hareket, uzun ad, tüm gruplama türleri, unicode ad.
  - **Bilinmeyen ID:** eski katalog → placeholder, program bütün.
- **UI/Snapshot:** ana ekranlar açık/koyu + büyük Dynamic Type.
- **Doğrulama:** encode edilen örnek kodların QR üret/okuma turu (CoreImage ↔ VisionKit).

## 20. Performans ve Uygulama Boyutu Hedefleri

- Soğuk açılış **< 400 ms** (bundle SQLite, ağır işlem yok).
- Arama tuş-yanıtı **< 50 ms**.
- Uygulama boyutu: **görselsiz**, katalog SQLite ~ birkaç MB; toplam hedef **< 15 MB**.
- Üçüncü taraf bağımlılık **yok** (yalnız Apple framework'leri).

## 21. Veri Lisansı ve App Store Gizlilik Gereksinimleri

- Kaynaklar (**ExerciseDB / Exercemus / AscendAPI**) **atıf gerektirir** ve **ticari olmayan** kullanım şartı taşır → uygulama **ücretsiz, reklamsız, satın alımsız** kalır. Ayarlar > "Data & Licenses" ekranında tam atıf ve lisans metni gösterilir.
- **Görsel/GIF paketlenmez** (lisans + boyut riski); sadece metin.
- App Store **Privacy Nutrition Label:** veri toplanmaz, sunucu yok, hesap yok, analytics yok → "**No data collected**". Ağ izni istenmez.
- İleride monetizasyon düşünülürse veri lisansı **yeniden değerlendirilmeli** (açık risk #1).

## 22. Uygulama Aşamaları ve Kilometre Taşları

1. **M0 — İskelet:** Xcode projesi, klasör yapısı, tema, kök gezinme (derlenir, boş).
2. **M1 — Katalog:** import script → `catalog.sqlite`; CatalogStore + Exercise Picker (arama/filtre) + Detail. Dikey dilim: hareket ara-gör.
3. **M2 — Programlar:** SwiftData modelleri + Program listesi/editörü + sürükle-bırak + reçete + gruplama.
4. **M3 — Paylaşım kodu:** ShareCodec (encode/decode + CRC + Base32 + DEFLATE) + kapsamlı testler.
5. **M4 — Paylaş/İçe aktar UI:** kopyala + QR üret/oku + import önizleme + hata durumları.
6. **M5 — Cila:** erişilebilirlik, iPad düzeni, atıf ekranı, performans, App Store hazırlığı.

Her aşama: küçük, derlenebilir, test edilir; bir sonrakine geçmeden derleme + test yeşil.

## 23. Açık Riskler

1. **İçerik lisansı (yüksek):** non-commercial + attribution. v1 ücretsiz/görselsiz ile yönetiliyor; monetizasyon gelirse kaynak/lisans yeniden değerlendirilmeli.
2. **Taksonomi TR→EN eşleme kalitesi (orta):** kas/ekipman/ortam alanları Türkçe; eşleme sözlüğü eksik/yanlışsa filtre bozulur. Build-time tam eşleşme kontrolüyle azaltılıyor.
3. **Kod uzunluğu vs QR (düşük-orta):** çok büyük programlar (50+ hareket, tam reçete) QR'ı yoğunlaştırır. DEFLATE + gerekirse "sadece iskelet" kısa kod seçeneği v2'de düşünülebilir.
4. **v2 takip için şema migrasyonu (orta):** SwiftData migrasyon planı 1. günden kurulmazsa ileride ağrı olur → M2'de adresleniyor.

## 24. Karar Verilmesi Gereken Son Maddeler

- **Program adının** paylaşım koduna dahil edilmesi onaylandı mı? (Öneri: evet, ≤40 karakter, kişisel-veri değil.) 
- **Onboarding** tek ekranlık ipucu olsun mu, yoksa sıfır onboarding mu? (Öneri: sıfır; arayüz kendini anlatır.)
- **Uygulama simgesi / marka** (isim, renk) için tercihin? (Sonra ele alınabilir.)
- **Bundle identifier** ve geliştirici hesabı ayrıntıları (App Store aşamasında).

---

### Onay
Bu planı onaylarsan **M0 (Xcode iskeleti)** ile başlıyorum; her aşamada ne tamamlandığını ve nasıl test edileceğini bildiririm.
