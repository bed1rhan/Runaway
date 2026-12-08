
import argparse
import time
import unicodedata
import requests

from db import get_connection


API_URL = "https://www.wikidata.org/w/api.php"

HEADERS = {
    "User-Agent": "RunawayAtlas/1.0 (Educational database project)"
}

HTTP = requests.Session()
HTTP.headers.update(HEADERS)


def api_request(params):
    for attempt in range(5):
        response = HTTP.get(
            API_URL,
            params=params,
            timeout=30
        )

        if response.status_code == 429:
            retry_after = response.headers.get("Retry-After", "")
            wait = int(retry_after) if retry_after.isdigit() else 60 * (attempt + 1)

            print(f"API limiti. {wait} saniye bekleniyor...")
            time.sleep(wait)
            continue

        response.raise_for_status()

        time.sleep(2)

        return response.json()

    raise requests.RequestException(
        "API istek limiti asılamadı."
    )


def normalize(text):
    text = text.casefold().replace("ı", "i")

    return "".join(
        char for char in unicodedata.normalize("NFKD", text)
        if not unicodedata.combining(char)
    )


def search_wikidata(name):
    data = api_request({
        "action": "wbsearchentities",
        "search": name,
        "language": "tr",
        "uselang": "tr",
        "type": "item",
        "limit": 10,
        "format": "json"
    })

    return data.get("search", [])


def get_entity(qid):
    data = api_request({
        "action": "wbgetentities",
        "ids": qid,
        "props": "claims|labels|descriptions|aliases",
        "languages": "tr|en",
        "format": "json"
    })

    return data["entities"][qid]


def get_claim(entity, property_id):
    claims = entity.get("claims", {}).get(property_id, [])

    for claim in claims:
        if claim.get("rank") == "deprecated":
            continue

        value = claim.get("mainsnak", {}).get("datavalue")

        if value:
            return value["value"]

    return None


def get_coordinates(entity):
    coordinates = get_claim(entity, "P625")

    if not coordinates:
        return None

    return (
        coordinates["latitude"],
        coordinates["longitude"]
    )


def get_places():
    with get_connection() as conn:
        return conn.execute("""
            SELECT
                p.place_id,
                p.name,
                p.place_type,
                co.iso_code,

                CASE
                    WHEN p.place_type = 'city'
                        THEN country_place.name

                    WHEN p.place_type = 'landmark'
                        THEN city_place.name

                    ELSE NULL
                END AS parent_name

            FROM places p

            LEFT JOIN countries co
                ON co.place_id = p.place_id

            LEFT JOIN cities ci
                ON ci.place_id = p.place_id

            LEFT JOIN places country_place
                ON country_place.place_id = ci.country_id

            LEFT JOIN landmarks lm
                ON lm.place_id = p.place_id

            LEFT JOIN places city_place
                ON city_place.place_id = lm.city_id

            WHERE p.wikidata_id IS NULL
              AND p.is_approved = TRUE

            ORDER BY
                CASE p.place_type
                    WHEN 'country' THEN 1
                    WHEN 'city' THEN 2
                    ELSE 3
                END,
                p.place_id
        """).fetchall()


def save_match(place_id, qid, coordinates):
    latitude, longitude = coordinates

    with get_connection() as conn:
        conn.execute("""
            UPDATE places
            SET wikidata_id = %s,
                latitude = %s,
                longitude = %s
            WHERE place_id = %s
        """, (
            qid,
            latitude,
            longitude,
            place_id
        ))


def find_candidates(place):
    results = search_wikidata(place["name"])

    if not results:
        return []

    ids = "|".join(result["id"] for result in results)

    data = api_request({
        "action": "wbgetentities",
        "ids": ids,
        "props": "claims|labels|descriptions",
        "languages": "tr|en",
        "format": "json"
    })

    entities = data.get("entities", {})
    candidates = []

    for result in results:
        qid = result["id"]
        entity = entities.get(qid, {})
        coordinates = get_coordinates(entity)

        if not coordinates:
            continue

        label = result.get("label", "")
        description = result.get("description", "")
        score = 0

        if normalize(label) == normalize(place["name"]):
            score += 40

        if place["place_type"] == "country":
            iso = get_claim(entity, "P297")

            if iso == place["iso_code"]:
                score += 100

        if place["parent_name"]:
            if normalize(place["parent_name"]) in normalize(description):
                score += 30

        candidates.append({
            "qid": qid,
            "label": label,
            "description": description,
            "coordinates": coordinates,
            "score": score
        })

    return sorted(
        candidates,
        key=lambda item: item["score"],
        reverse=True
    )


def process_place(place, auto=False):
    print("\n" + "=" * 60)

    print(
        f'{place["place_id"]} | '
        f'{place["name"]} | '
        f'{place["place_type"]}'
    )

    if place["parent_name"]:
        print("Bagli oldugu yer:", place["parent_name"])

    candidates = find_candidates(place)

    if not candidates:
        print("Eslesme bulunamadi.")
        return False

    best = candidates[0]

    # Yalnizca ISO kodu dogrulanan ulkeleri
    # otomatik olarak kaydet.
    if auto and place["place_type"] == "country":
        if best["score"] >= 100:
            save_match(
                place["place_id"],
                best["qid"],
                best["coordinates"]
            )

            print("Otomatik eslesti:", best["qid"])
            return True

    for index, candidate in enumerate(candidates, 1):
        print(
            f'{index}. {candidate["label"]} '
            f'({candidate["qid"]})'
        )

        print("   ", candidate["description"])
        print("   ", candidate["coordinates"])

    print("0. Atla")
    print("q. Cikis")

    while True:
        choice = input("Secim: ").strip().lower()

        if choice == "q":
            raise KeyboardInterrupt

        if choice == "0":
            return False

        if choice.isdigit():
            index = int(choice) - 1

            if 0 <= index < len(candidates):
                selected = candidates[index]

                save_match(
                    place["place_id"],
                    selected["qid"],
                    selected["coordinates"]
                )

                print("Kaydedildi:", selected["qid"])
                return True

        print("Gecersiz secim.")


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument("--limit", type=int)
    parser.add_argument("--auto", action="store_true")

    args = parser.parse_args()

    places = get_places()

    if args.limit:
        places = places[:args.limit]

    success = 0
    skipped = 0

    print("Islenecek kayit:", len(places))

    try:
        for place in places:
            try:
                if process_place(place, args.auto):
                    success += 1
                else:
                    skipped += 1

            except requests.RequestException as error:
                print("API hatasi:", error)
                skipped += 1
                time.sleep(5)

            time.sleep(0.5)

    except KeyboardInterrupt:
        print("\nIslem durduruldu.")

    print("\n" + "=" * 60)
    print("Kaydedilen:", success)
    print("Atlanan:", skipped)


if __name__ == "__main__":
    main()