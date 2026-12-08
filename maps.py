
from flask import Blueprint, jsonify, session
from db import get_connection


maps = Blueprint("maps", __name__)


@maps.get("/api/atlas")
def atlas_data():

    with get_connection() as conn:
        places = conn.execute("""
            SELECT
                p.place_id,
                p.name,
                p.place_type,
                p.latitude,
                p.longitude,
                get_place_score(p.place_id) AS score

            FROM places p

            WHERE p.is_approved = TRUE
              AND p.latitude IS NOT NULL
              AND p.longitude IS NOT NULL

            ORDER BY p.name
        """).fetchall()

    return jsonify(places)


@maps.get("/api/location/<int:place_id>")
def location_data(place_id):

    with get_connection() as conn:
        place = conn.execute("""
            SELECT
                p.place_id,
                p.name,
                p.place_type,
                p.latitude,
                p.longitude,
                p.image_source,
                p.image_author,
                p.image_license,
                p.image_license_url

            FROM places p

            WHERE p.place_id = %s
              AND (
                  p.is_approved = TRUE
                  OR p.created_by = %s
                  OR EXISTS (
                      SELECT 1
                      FROM users
                      WHERE user_id = %s
                        AND is_admin = TRUE
                  )
              )
        """, (
            place_id,
            session.get("user_id"),
            session.get("user_id")
        )).fetchone()

    if not place:
        return jsonify({"error": "Yer bulunamadi"}), 404

    return jsonify(place)


@maps.get("/api/passport/<username>")
def passport_data(username):

    with get_connection() as conn:

        user = conn.execute("""
            SELECT user_id
            FROM users
            WHERE username = %s
        """, (username,)).fetchone()

        if not user:
            return jsonify({"error": "Kullanici bulunamadi"}), 404

        visits = conn.execute("""
            SELECT
                p.place_id,
                p.name,
                p.place_type,
                p.latitude,
                p.longitude,
                c.iso_code,
                v.first_visit_date,
                v.last_visit_date

            FROM visits v

            JOIN places p
                ON p.place_id = v.place_id

            LEFT JOIN countries c
                ON c.place_id = p.place_id

            WHERE v.user_id = %s
              AND (
                  p.is_approved = TRUE
                  OR v.user_id = %s
              )

            ORDER BY p.name
        """, (
            user["user_id"],
            session.get("user_id")
        )).fetchall()

    return jsonify(visits)