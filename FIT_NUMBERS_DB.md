# Fit Numbers DB

`FitNumbersDB.sqlite`, Fit Numbers için yalnızca hareket adları ve arama
alternatiflerini içeren, sürümlenebilir katalogdur.

Mevcut `1.0.0` sürümü **2.473 hareket** ve **1.444 arama alternatifi** içerir.
İlk 2.305 hareketin paylaşım ID'leri korunmuş, 168 yeni hareket `2306–2473`
aralığına eklenmiştir.

## Kapsam

- Kalıcı ve ardışık sayısal ID
- Kullanıcıya gösterilen İngilizce hareket adı
- İngilizce, Türkçe ve salon jargonundan arama alternatifleri
- FTS5 tam metin araması
- Açıklama, talimat, görsel, video, kas ve ekipman sınıflandırması içermez

“Bütün hareketler” sonlu ve evrensel bir standart değildir. Yeni ekipmanlar,
markalı makineler, yerel adlandırmalar ve küçük teknik varyasyonlar sürekli
üretilebilir. Bu nedenle hedef, adı bulunan yaygın fitness, bodybuilding,
calisthenics, strongman, kondisyon, mobilite ve prehab hareketlerinin
sürümlenmiş kapsamıdır. Yeni kayıtlar yalnızca sona eklenir; eski ID hiçbir
zaman başka harekete verilmez.

## Üretim

```sh
python3 Tools/build_fit_numbers_names_db.py
python3 Tools/validate_fit_numbers_names_db.py
```

Çıktı:

```text
fit numbers/fit numbers/Resources/FitNumbersDB.sqlite
```

## Şema

```sql
CREATE TABLE exercise_name (
    id        INTEGER PRIMARY KEY,
    code      TEXT NOT NULL UNIQUE,
    name      TEXT NOT NULL COLLATE NOCASE UNIQUE,
    alt_names TEXT NOT NULL DEFAULT ''
);
```

`exercise_name_fts`, `name` ve `alt_names` alanlarını
`unicode61 remove_diacritics 2` ile indeksler.

## Hak ve provenans notu

Tek tek kısa hareket adları ortak fitness terminolojisi olarak tutulur.
Veritabanında kaynak açıklama, talimat, görsel veya medya bulunmaz. Bununla
birlikte, derlemenin bütünü için “tamamen bağımsız/münhasır hak” iddiası ticari
yayından önce proje düzeyinde hukuk kontrolünden geçirilmelidir.
