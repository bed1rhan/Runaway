
import json
from pathlib import Path

import requests


URL = (
    "https://raw.githubusercontent.com/"
    "datasets/geo-countries/master/data/countries.geojson"
)

DATA_DIR = Path(__file__).resolve().parent / "static" / "data"
DATA_DIR.mkdir(parents=True, exist_ok=True)

DESTINATION = DATA_DIR / "countries.geojson"


def main():

    if DESTINATION.exists():
        print("Ulke sinirlari zaten mevcut.")
        return

    print("Dunya haritasi indiriliyor...")

    response = requests.get(URL, timeout=120)
    response.raise_for_status()

    data = response.json()

    if data.get("type") != "FeatureCollection":
        raise ValueError("Gecersiz GeoJSON dosyasi.")

    with DESTINATION.open("w", encoding="utf-8") as file:
        json.dump(data, file, ensure_ascii=False)

    print("Kaydedildi:", DESTINATION)
    print("Toplam bolge:", len(data["features"]))


if __name__ == "__main__":
    main()