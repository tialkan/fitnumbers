# Fit Numbers Exercise Catalog v1

Bu paket, `fitness-bodybuilding-hareketleri-ana-katalog.xlsx` dosyasındaki tekil hareketlerin iOS uygulamasında kullanılmak üzere normalize edilmiş sürümüdür.

## Dosyalar

- `exercises.v1.json`: Uygulamanın kaynak kataloğu.
- `exercises.v1.schema.json`: JSON Schema doğrulama tanımı.
- `catalog-manifest.v1.json`: Dosya boyutu ve SHA-256 bütünlük bilgisi.

## Kimlik kuralları

- `id` ve `code` değerleri yayımlandıktan sonra kalıcıdır.
- Kodlar her katalog üretiminde yeniden sıralanmaz.
- Bir hareket silinirse kimliği veya kodu başka harekete verilmez.
- Yeni hareketler mevcut en büyük kimlikten sonra eklenir.
- Hareket adı değişse bile kimlik değişmez.
- Program paylaşım formatı adları değil, kimlikleri/kodları taşır.
- `code`, büyük-küçük harfe duyarlı iki karakterli Base62 değeridir.
- İki karakterli kapasite 3.844 harekettir.
- Bu kapasite aşılmadan önce yeni bir şema/protokol sürümü tasarlanmalıdır.

## Sürüm alanları

- `schemaVersion`: JSON yapısı değiştiğinde artırılır.
- `catalogVersion`: Aynı şema içinde hareketler eklendiğinde veya içerik düzeltildiğinde artırılır.

## Örnek kayıt

```json
{
  "id": 0,
  "code": "00",
  "legacyId": "HRK-0001",
  "name": "3/4 Sit-Up",
  "aliases": [],
  "categories": [
    "calisthenics",
    "strength"
  ],
  "bodyParts": [
    "waist_core"
  ],
  "primaryMuscles": [
    "abs"
  ],
  "secondaryMuscles": [
    "lower_back",
    "hip_flexors"
  ],
  "equipment": [
    "none",
    "body_weight"
  ],
  "equipmentClass": "bodyweight_or_none",
  "environment": "home_no_equipment",
  "movementFamily": "core",
  "sourceRefs": [
    {
      "source": "exercemus",
      "id": "3 4 sit up"
    },
    {
      "source": "exercise_db",
      "id": "2gPfomN"
    }
  ]
}
```

## Swift tarafı için not

Katalog uygulama paketinde salt okunur kaynak olarak tutulabilir. Kullanıcının programları ayrı bir SwiftData deposunda yalnızca hareket `id` değerlerine referans vermelidir. Kategori, ekipman, kas ve ortam değerleri kullanıcıya doğrudan gösterilecek metinler değil, yerelleştirilebilir sabit enum anahtarlarıdır.

## Lisans

Kaynak lisans ve atıf notları `exercises.v1.json > sources` alanındadır. Özellikle ExerciseDB verisinin ticari kullanım koşulları App Store yayını öncesinde ayrıca doğrulanmalıdır.
