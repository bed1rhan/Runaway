# Runaway

[English](README.md) | [Türkçe](README.tr.md)

Ülkeleri, şehirleri ve turistik noktaları keşfetmek, kaydetmek ve değerlendirmek için geliştirilmiş kişisel dünya atlası.

Runaway, Letterboxd konseptinden ilham alan, mekân odaklı bir sosyal günlük uygulamasıdır. Seyahat planlamaktan ziyade ziyaret edilen yerlerin kaydedilmesine, deneyimlerin paylaşılmasına ve kişisel seyahat geçmişinin oluşturulmasına odaklanır.

**Güncel sürüm:** v0.9.0-beta

## Özellikler

- Ülkeleri, şehirleri ve turistik noktaları poster, liste ve harita görünümlerinde inceleme.
- Ziyaretleri tarih, amaç ve kişisel notlarla kaydetme.
- Yerleri önceden tanımlanmış kriterler üzerinden puanlama.
- Herkese açık yorum oluşturma ve güncelleme.
- Yerleri kişisel ve topluluk puanları üzerinden karşılaştırma.
- Favori ve ziyaret etmek istenen yer listeleri oluşturma.
- Ziyaret istatistikleri ve interaktif dünya haritasıyla kişisel pasaport oluşturma.
- Şehir veya turistik nokta ziyaretlerinde üst coğrafi konumların otomatik kaydedilmesi.
- Yönetici onay sistemiyle yeni yer ekleme.

## Ekran Görüntüleri

### Ana Sayfa

![Ana Sayfa](docs/screenshots/home.png)

### Atlas

![Atlas](docs/screenshots/atlas.png)

| Kişisel Pasaport | Kişisel Dünya Haritası |
|---|---|
| ![Pasaport](docs/screenshots/passport.png) | ![Dünya Haritası](docs/screenshots/map.png) |

| Kriter Puanları | Yer Karşılaştırması |
|---|---|
| ![Kriter Puanları](docs/screenshots/deatils.png) | ![Karşılaştırma](docs/screenshots/comparison.png) |


## Kullanılan Teknolojiler

| Bileşen | Teknoloji |
|---|---|
| Backend | Python, Flask |
| Veritabanı | PostgreSQL 17 |
| Veritabanı Sürücüsü | Psycopg 3 |
| Frontend | HTML, CSS, JavaScript, Jinja2 |
| Haritalar | Leaflet, OpenStreetMap |
| Coğrafi Veriler | Wikidata |
| Fotoğraflar | Wikimedia Commons |
| Veritabanı Modelleme | Draw.io |

Proje Database-First yaklaşımıyla geliştirilmiştir. ORM yerine doğrudan SQL kullanılmaktadır.

## Veritabanı

İlişkisel veritabanı 15 tablo, uygulamada kullanılan dört veritabanı fonksiyonu ve dört tetikleyiciden oluşmaktadır.

### Veri Seti

| Veri | Sayı |
|---|---:|
| Kıta | 7 |
| Ülke | 40 |
| Şehir | 180 |
| Turistik Nokta | 110 |
| Toplam Yer | 330 |
| Yer Fotoğrafı | 286 |
| Coğrafi Koordinat | 309 |
| Puanlama Kriteri | 16 |

### Veritabanı Fonksiyonları

| Fonksiyon | Görevi |
|---|---|
| `get_place_score` | Bir yerin topluluk puanını hesaplar. |
| `get_user_statistics` | Kullanıcının ziyaret ve etkinlik istatistiklerini döndürür. |
| `get_country_city_score` | Ülkenin puanlanan şehirlerinden ülke puanı hesaplar. |
| `compare_places` | İki yeri puanlama kriterleri üzerinden karşılaştırır. |

### Tetikleyiciler

| Tetikleyici | Görevi |
|---|---|
| `update_review_timestamp` | Yorumların güncellenme tarihini değiştirir. |
| `validate_favorite` | Ziyaret edilmemiş yerlerin favorilere eklenmesini engeller. |
| `validate_rating_criterion` | Puanlama kriterlerinin yer türüne uygunluğunu kontrol eder. |
| `auto_parent_visit` | Üst coğrafi konumların ziyaretlerini otomatik oluşturur. |

### Varlık-İlişki Diyagramı

Veritabanında yerlerin ülke, şehir ve turistik nokta olarak özelleştirilmesi ortak birincil anahtar yapısıyla modellenmiştir.

[ER diyagramının tam boyutunu görüntüle](docs/runaway_er.svg)

![Varlık-İlişki Diyagramı](docs/runaway_er.png)

## Kurulum

### Gereksinimler

- Python 3.13 veya uyumlu bir sürüm
- PostgreSQL 17
- Git

### 1. Repository'yi klonla

```bash
git clone https://github.com/bed1rhan/Runaway.git
cd Runaway
```

### 2. Sanal ortam oluştur

```bash
python -m venv .venv
```

Windows:

```powershell
.venv\Scripts\Activate.ps1
```

Linux / macOS:

```bash
source .venv/bin/activate
```

### 3. Bağımlılıkları yükle

```bash
pip install -r requirements.txt
```

### 4. Veritabanını oluştur

```bash
psql -U postgres -d postgres -c "CREATE DATABASE runaway;"
psql -U postgres -d runaway -v ON_ERROR_STOP=1 --single-transaction -f database/runaway.sql
```

PostgreSQL sistem PATH değişkeninde bulunmuyorsa psql çalıştırılabilir dosyasının tam yolunu kullan.

### 5. Ortam değişkenlerini yapılandır

`.env.example` dosyasını `.env` olarak kopyala ve PostgreSQL bağlantı bilgilerini düzenle.

```dotenv
DB_HOST=localhost
DB_PORT=5432
DB_NAME=runaway
DB_USER=postgres
DB_PASSWORD=your_postgresql_password
SECRET_KEY=your_generated_secret_key
```

Gizli anahtar oluşturmak için:

```bash
python -c "import secrets; print(secrets.token_hex(32))"
```

### 6. Örnek hesapları yapılandır (isteğe bağlı)

Veritabanında üç örnek kullanıcı bulunmaktadır. Bu hesapların orijinal giriş bilgileri dağıtılmamaktadır.

Yerel hesap şifrelerini belirlemek için:

```bash
python setup_users.py
```

Alternatif olarak uygulama üzerinden yeni bir hesap oluşturabilirsin.

### 7. Uygulamayı çalıştır

```bash
python app.py
```

Tarayıcıdan http://127.0.0.1:5000 adresini aç.

Flask geliştirme sunucusu yerel geliştirme amaçlıdır ve üretim ortamında kullanılmak üzere tasarlanmamıştır.

## Proje Yapısı

```text
Runaway/
├── database/
│   └── runaway.sql
├── docs/
│   ├── runaway_er.drawio
│   ├── runaway_er.png
│   ├── runaway_er.svg
│   └── image_credits.csv
├── static/
│   ├── data/
│   ├── images/
│   ├── js/
│   └── favicon.svg
├── templates/
├── app.py
├── db.py
├── maps.py
├── fetch_boundaries.py
├── fetch_geodata.py
├── fetch_images.py
├── setup_users.py
├── requirements.txt
├── .env.example
└── .gitignore
```

## Testler

Beta sürümü 43 manuel işlevsel test üzerinden değerlendirilmiştir.

Test kapsamı:

- Kullanıcı kimlik doğrulama
- Arama ve filtreleme
- Ekleme, okuma, güncelleme ve silme işlemleri
- Veritabanı fonksiyonları ve tetikleyicileri
- Referans bütünlüğü
- Yönetici işlemleri
- Veri kalıcılığı

43 işlevsel testin tamamı başarılı olmuştur.

Dağıtılan SQL yedeği ayrıca bağımsız bir PostgreSQL veritabanına başarıyla geri yüklenmiştir.

## Bilinen Kısıtlamalar

- Bazı yerlerin fotoğrafları veya coğrafi koordinatları eksiktir.
- Coğrafi eşleşmelerin ve fotoğrafların tamamı ayrıntılı olarak doğrulanmamıştır.
- Mevcut veri seti 330 yerle sınırlıdır.
- Uygulama arayüzü şu anda Türkçedir.
- Harita katmanları ve bazı harici kaynaklar internet bağlantısı gerektirir.
- Üretim ortamına dağıtım, güvenlik denetimi ve büyük ölçekli performans testleri mevcut beta sürümünün kapsamı dışındadır.

## Veri Kaynakları ve Atıflar

- [Wikidata](https://www.wikidata.org/) — Coğrafi veriler.
- [Wikimedia Commons](https://commons.wikimedia.org/) — Yer fotoğrafları.
- [OpenStreetMap](https://www.openstreetmap.org/copyright) — Harita verileri.
- [Leaflet](https://leafletjs.com/) — İnteraktif harita kütüphanesi.
- [Geo Countries](https://github.com/datasets/geo-countries) — Ülke sınırları.

Fotoğrafların kaynakları, sahipleri ve lisansları [image_credits.csv](docs/image_credits.csv) dosyasında belirtilmiştir.

Fotoğraflar yeniden boyutlandırılmış veya JPEG formatına dönüştürülmüş olabilir. Üçüncü taraf içerikler kendi lisans koşullarına tabidir.


## Geliştirici

Bedirhan Bayram

[GitHub](https://github.com/bed1rhan)


---


<div align="center">
  <strong>AXOLOTL TECHNOLOGY</strong><br>
  by Bedirhan Bayram<br>
  © 2026
</div>