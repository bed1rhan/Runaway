
import argparse
import html
import re
import time

from io import BytesIO
from pathlib import Path

import requests
from PIL import Image, ImageOps

from db import get_connection
from fetch_geodata import get_entity, get_claim


COMMONS_API = "https://commons.wikimedia.org/w/api.php"

HEADERS = {
    "User-Agent": "RunawayAtlas/1.0 (Educational database project)"
}

IMAGE_DIR = Path(__file__).resolve().parent / "static" / "images"

IMAGE_DIR.mkdir(parents=True, exist_ok=True)

HTTP = requests.Session()
HTTP.headers.update(HEADERS)


def clean_html(value):
    value = re.sub(r"<[^>]+>", "", value or "")
    return html.unescape(value).strip()


def get_places():
    with get_connection() as conn:
        return conn.execute("""
            SELECT
                place_id,
                name,
                wikidata_id,
                image_source

            FROM places

            WHERE wikidata_id IS NOT NULL
              AND is_approved = TRUE

            ORDER BY place_id
        """).fetchall()


def get_image_name(qid):
    entity = get_entity(qid)

    return get_claim(entity, "P18")


def get_image_information(filename):
    response = HTTP.get(
        COMMONS_API,
        params={
            "action": "query",
            "titles": "File:" + filename,
            "prop": "imageinfo",
            "iiprop": "url|extmetadata|mime",
            "iiurlwidth": 1200,
            "format": "json"
        },
        timeout=30
    )

    response.raise_for_status()

    pages = response.json()["query"]["pages"]

    for page in pages.values():
        imageinfo = page.get("imageinfo", [])

        if imageinfo:
            return imageinfo[0]

    return None


def metadata_value(metadata, key):
    return clean_html(
        metadata.get(key, {}).get("value", "")
    )


def allowed_license(license_name):
    license_name = license_name.upper()

    return (
        license_name.startswith("CC BY")
        or license_name.startswith("CC0")
        or license_name == "PUBLIC DOMAIN"
    )


def download_image(url, destination):
    response = HTTP.get(
        url,
        timeout=60
    )

    response.raise_for_status()

    with Image.open(BytesIO(response.content)) as source:
        image = ImageOps.exif_transpose(source)
        image = image.convert("RGB")

        image.thumbnail((1200, 1200))

        image.save(
            destination,
            format="JPEG",
            quality=85,
            optimize=True
        )


def save_metadata(place_id, information):
    metadata = information.get("extmetadata", {})

    source = information.get("descriptionurl")
    author = metadata_value(metadata, "Artist")
    license_name = metadata_value(metadata, "LicenseShortName")
    license_url = metadata_value(metadata, "LicenseUrl")

    with get_connection() as conn:
        conn.execute("""
            UPDATE places

            SET image_source = %s,
                image_author = %s,
                image_license = %s,
                image_license_url = %s

            WHERE place_id = %s
        """, (
            source,
            author,
            license_name,
            license_url,
            place_id
        ))


def process_place(place):
    destination = IMAGE_DIR / f'{place["place_id"]}.jpg'

    if destination.exists() and place["image_source"]:
        print("Zaten mevcut:", place["name"])
        return "existing"

    print("Isleniyor:", place["name"])

    filename = get_image_name(place["wikidata_id"])

    if not filename:
        print("  Gorsel bulunamadi.")
        return "missing"

    information = get_image_information(filename)

    if not information:
        print("  Gorsel bilgisi bulunamadi.")
        return "missing"

    metadata = information.get("extmetadata", {})

    license_name = metadata_value(
        metadata,
        "LicenseShortName"
    )

    if not allowed_license(license_name):
        print("  Lisans kontrolu gerekli:", license_name)
        return "missing"

    image_url = information.get("thumburl") or information.get("url")

    if not image_url:
        return "missing"

    download_image(image_url, destination)

    save_metadata(place["place_id"], information)

    print("  Kaydedildi:", destination.name)
    print("  Lisans:", license_name)

    return "success"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int)

    args = parser.parse_args()

    places = get_places()

    if args.limit:
        places = places[:args.limit]

    counters = {
        "success": 0,
        "existing": 0,
        "missing": 0,
        "error": 0
    }

    try:
        for place in places:
            try:
                result = process_place(place)
                counters[result] += 1

            except Exception as error:
                counters["error"] += 1
                print("  Hata:", error)

            time.sleep(1)

    except KeyboardInterrupt:
        print("\nIslem durduruldu.")

    print("\n" + "=" * 60)
    print("Indirilen:", counters["success"])
    print("Zaten mevcut:", counters["existing"])
    print("Bulunamayan:", counters["missing"])
    print("Hatali:", counters["error"])


if __name__ == "__main__":
    main()