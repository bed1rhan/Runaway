import os
import secrets
import hmac
from maps import maps
from datetime import date
from decimal import Decimal, InvalidOperation
from functools import wraps

from flask import (
    Flask, render_template, request, redirect,
    url_for, session, flash, abort
)

from werkzeug.security import (
    generate_password_hash,
    check_password_hash
)

from psycopg import Error
from db import get_connection


app = Flask(__name__)
app.register_blueprint(maps)
app.secret_key = os.environ["SECRET_KEY"]

app.config.update(
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax"
)

PLACE_TYPES = {
    "country": "Ülke",
    "city": "Şehir",
    "landmark": "Turistik Nokta"
}


# ==========================================
# VERITABANI YARDIMCI FONKSIYONLARI
# ==========================================

def fetch_all(query, params=()):
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(query, params)
            return cur.fetchall()


def fetch_one(query, params=()):
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(query, params)
            return cur.fetchone()


def execute(query, params=()):
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(query, params)


def current_user_id():
    return session.get("user_id")


def login_required(function):
    @wraps(function)
    def wrapper(*args, **kwargs):
        if not current_user_id():
            flash("Önce giriş yapmalısın.", "error")
            return redirect(url_for("login"))

        return function(*args, **kwargs)

    return wrapper


def admin_required(function):
    @wraps(function)
    def wrapper(*args, **kwargs):
        user = fetch_one(
            "SELECT is_admin FROM users WHERE user_id = %s",
            (current_user_id(),)
        )

        if not user or not user["is_admin"]:
            abort(403)

        return function(*args, **kwargs)

    return wrapper


def visible_place(place_id):
    place = fetch_one("""
        SELECT *
        FROM places
        WHERE place_id = %s
          AND (
              is_approved = TRUE
              OR created_by = %s
              OR EXISTS (
                  SELECT 1 FROM users
                  WHERE user_id = %s AND is_admin = TRUE
              )
          )
    """, (place_id, current_user_id(), current_user_id()))

    if not place:
        abort(404)

    return place


# ==========================================
# GUVENLIK VE ORTAK SABLON DEGISKENLERI
# ==========================================

@app.before_request
def csrf_protection():
    if request.method == "POST":
        expected = session.get("csrf_token", "")
        received = request.form.get("csrf_token", "")

        if not expected or not hmac.compare_digest(
            expected, received
        ):
            abort(400)


@app.context_processor
def inject_globals():
    if "csrf_token" not in session:
        session["csrf_token"] = secrets.token_hex(32)

    return {
        "place_types": PLACE_TYPES,
        "csrf_token": session["csrf_token"]
    }


# ==========================================
# ANA SAYFA
# ==========================================

@app.route("/")
def home():
    statistics = fetch_all("""
        SELECT place_type, COUNT(*) AS total
        FROM places
        WHERE is_approved = TRUE
        GROUP BY place_type
    """)

    popular_places = fetch_all("""
        SELECT
            place_id,
            name,
            place_type,
            get_place_score(place_id) AS score
        FROM places
        WHERE is_approved = TRUE
        ORDER BY score DESC NULLS LAST
        LIMIT 8
    """)

    return render_template(
        "index.html",
        statistics=statistics,
        popular_places=popular_places
    )


# ==========================================
# KULLANICI KAYIT VE GIRIS
# ==========================================

@app.route("/register", methods=["GET", "POST"])
def register():
    if request.method == "POST":
        username = request.form["username"].strip()
        email = request.form["email"].strip().lower()
        display_name = request.form["display_name"].strip()
        password = request.form["password"]

        if (
            not username or len(username) > 30
            or not email or len(email) > 255
            or not display_name or len(display_name) > 100
            or len(password) < 8
        ):
            flash("Kayıt bilgilerini kontrol et.", "error")
            return render_template("register.html")

        try:
            with get_connection() as conn:
                with conn.cursor() as cur:
                    cur.execute("""
                        INSERT INTO users (
                            username, email, password_hash
                        )
                        VALUES (%s, %s, %s)
                        RETURNING user_id
                    """, (
                        username,
                        email,
                        generate_password_hash(password)
                    ))

                    user_id = cur.fetchone()["user_id"]

                    cur.execute("""
                        INSERT INTO profiles (
                            user_id, display_name
                        )
                        VALUES (%s, %s)
                    """, (user_id, display_name))

            flash("Hesabın oluşturuldu.", "success")
            return redirect(url_for("login"))

        except Error:
            flash(
                "Kullanıcı adı veya e-posta kullanılıyor olabilir.",
                "error"
            )

    return render_template("register.html")


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username = request.form["username"].strip()
        password = request.form["password"]

        user = fetch_one("""
            SELECT *
            FROM users
            WHERE username = %s
        """, (username,))

        if user and check_password_hash(
            user["password_hash"], password
        ):
            session.clear()
            session["user_id"] = user["user_id"]
            session["username"] = user["username"]
            session["is_admin"] = user["is_admin"]

            flash("Giriş başarılı.", "success")

            return redirect(url_for("home"))

        flash("Kullanıcı adı veya şifre hatalı.", "error")

    return render_template("login.html")


@app.route("/logout", methods=["POST"])
def logout():
    session.clear()
    return redirect(url_for("home"))


# ==========================================
# YERLERI LISTELEME VE ARAMA
# ==========================================

@app.route("/places")
def places():
    search = request.args.get("search", "").strip()
    place_type = request.args.get("type", "")

    query = """
        SELECT
            place_id,
            name,
            place_type,
            is_approved,
            get_place_score(place_id) AS score
        FROM places
        WHERE (
            is_approved = TRUE OR created_by = %s
        )
        AND name ILIKE %s
    """

    params = [current_user_id(), f"%{search}%"]

    if place_type in PLACE_TYPES:
        query += " AND place_type = %s"
        params.append(place_type)

    query += " ORDER BY name"

    results = fetch_all(query, params)

    return render_template(
        "places.html",
        places=results,
        search=search,
        place_type=place_type
    )


# ==========================================
# YER DETAY SAYFASI
# ==========================================

@app.route("/places/<int:place_id>")
def place_detail(place_id):
    place = visible_place(place_id)

    score = fetch_one("""
        SELECT get_place_score(%s) AS score
    """, (place_id,))

    place["score"] = score["score"]

    city_score = None
    parent = None
    children = []

    if place["place_type"] == "country":
        result = fetch_one("""
            SELECT get_country_city_score(%s) AS score
        """, (place_id,))

        city_score = result["score"]

        children = fetch_all("""
            SELECT p.place_id, p.name
            FROM cities c
            JOIN places p ON p.place_id = c.place_id
            WHERE c.country_id = %s
              AND p.is_approved = TRUE
            ORDER BY p.name
        """, (place_id,))

    elif place["place_type"] == "city":
        parent = fetch_one("""
            SELECT p.place_id, p.name
            FROM cities c
            JOIN places p ON p.place_id = c.country_id
            WHERE c.place_id = %s
        """, (place_id,))

        children = fetch_all("""
            SELECT p.place_id, p.name
            FROM landmarks l
            JOIN places p ON p.place_id = l.place_id
            WHERE l.city_id = %s
              AND p.is_approved = TRUE
            ORDER BY p.name
        """, (place_id,))

    elif place["place_type"] == "landmark":
        parent = fetch_one("""
            SELECT p.place_id, p.name
            FROM landmarks l
            JOIN places p ON p.place_id = l.city_id
            WHERE l.place_id = %s
        """, (place_id,))

    reviews = fetch_all("""
        SELECT
            u.username,
            pr.display_name,
            r.comment,
            r.created_at,
            ROUND(AVG(rt.score), 2) AS score
        FROM reviews r
        JOIN visits v ON r.visit_id = v.visit_id
        JOIN users u ON v.user_id = u.user_id
        LEFT JOIN profiles pr ON u.user_id = pr.user_id
        LEFT JOIN ratings rt ON r.review_id = rt.review_id
        WHERE v.place_id = %s
        GROUP BY r.review_id, u.username, pr.display_name
        ORDER BY r.created_at DESC
    """, (place_id,))

    criteria = fetch_all("""
        SELECT
            rc.name,
            ROUND(AVG(rt.score), 2) AS score
        FROM rating_criteria rc
        JOIN ratings rt ON rt.criterion_id = rc.criterion_id
        JOIN reviews r ON r.review_id = rt.review_id
        JOIN visits v ON v.visit_id = r.visit_id
        WHERE v.place_id = %s
        GROUP BY rc.criterion_id, rc.name
        ORDER BY rc.criterion_id
    """, (place_id,))

    visit = None
    favorite = None
    wished = None

    if current_user_id():
        params = (current_user_id(), place_id)

        visit = fetch_one("""
            SELECT * FROM visits
            WHERE user_id = %s AND place_id = %s
        """, params)

        favorite = fetch_one("""
            SELECT * FROM favorites
            WHERE user_id = %s AND place_id = %s
        """, params)

        wished = fetch_one("""
            SELECT * FROM wishlist
            WHERE user_id = %s AND place_id = %s
        """, params)

    return render_template(
        "place_detail.html",
        place=place,
        city_score=city_score,
        parent=parent,
        children=children,
        reviews=reviews,
        criteria=criteria,
        visit=visit,
        favorite=favorite,
        wished=wished
    )


# ==========================================
# ZIYARET EKLEME VE GUNCELLEME
# ==========================================

@app.route("/visit/<int:place_id>", methods=["GET", "POST"])
@login_required
def save_visit(place_id):
    place = visible_place(place_id)

    visit = fetch_one("""
        SELECT * FROM visits
        WHERE user_id = %s AND place_id = %s
    """, (current_user_id(), place_id))

    purposes = fetch_all("""
        SELECT * FROM visit_purposes
        ORDER BY purpose_id
    """)

    category = (
        "landmark"
        if place["place_type"] == "landmark"
        else "geographic"
    )

    criteria = fetch_all("""
        SELECT * FROM rating_criteria
        WHERE category IN (%s, 'common')
        ORDER BY criterion_id
    """, (category,))

    review = None
    saved_ratings = {}

    if visit:
        review = fetch_one("""
            SELECT * FROM reviews
            WHERE visit_id = %s
        """, (visit["visit_id"],))

        if review:
            rows = fetch_all("""
                SELECT criterion_id, score
                FROM ratings
                WHERE review_id = %s
            """, (review["review_id"],))

            saved_ratings = {
                row["criterion_id"]: row["score"]
                for row in rows
            }

    if request.method == "POST":
        try:
            first_date = date.fromisoformat(
                request.form["first_visit_date"]
            )

            last_date = date.fromisoformat(
                request.form["last_visit_date"]
            )

            if first_date > last_date or last_date > date.today():
                raise ValueError("Geçersiz ziyaret tarihi.")

            purpose_id = request.form.get("purpose_id") or None
            notes = request.form.get("notes", "")
            comment = request.form.get("comment", "")

            if len(comment) > 1000:
                raise ValueError("Yorum en fazla 1000 karakter olabilir.")

            scores = []

            for criterion in criteria:
                criterion_id = criterion["criterion_id"]

                score = Decimal(
                    request.form[f"score_{criterion_id}"]
                )

                if (
                    not score.is_finite()
                    or score < 0
                    or score > 10
                    or score != score.quantize(Decimal("0.1"))
                ):
                    raise ValueError("Geçersiz kriter puanı.")

                scores.append((criterion_id, score))

            with get_connection() as conn:
                with conn.cursor() as cur:
                    cur.execute("""
                        INSERT INTO visits (
                            user_id,
                            place_id,
                            purpose_id,
                            first_visit_date,
                            last_visit_date,
                            notes,
                            is_automatic
                        )
                        VALUES (%s, %s, %s, %s, %s, %s, FALSE)
                        ON CONFLICT (user_id, place_id)
                        DO UPDATE SET
                            purpose_id = EXCLUDED.purpose_id,
                            first_visit_date = EXCLUDED.first_visit_date,
                            last_visit_date = EXCLUDED.last_visit_date,
                            notes = EXCLUDED.notes,
                            is_automatic = FALSE
                        RETURNING visit_id
                    """, (
                        current_user_id(),
                        place_id,
                        purpose_id,
                        first_date,
                        last_date,
                        notes
                    ))

                    visit_id = cur.fetchone()["visit_id"]

                    cur.execute("""
                        INSERT INTO reviews (visit_id, comment)
                        VALUES (%s, %s)
                        ON CONFLICT (visit_id)
                        DO UPDATE SET comment = EXCLUDED.comment
                        RETURNING review_id
                    """, (visit_id, comment))

                    review_id = cur.fetchone()["review_id"]

                    cur.execute("""
                        DELETE FROM ratings
                        WHERE review_id = %s
                    """, (review_id,))

                    for criterion_id, score in scores:
                        cur.execute("""
                            INSERT INTO ratings (
                                review_id, criterion_id, score
                            )
                            VALUES (%s, %s, %s)
                        """, (
                            review_id, criterion_id, score
                        ))

                    cur.execute("""
                        SELECT COUNT(*) AS total
                        FROM ratings
                        WHERE review_id = %s
                    """, (review_id,))

                    if cur.fetchone()["total"] != len(criteria):
                        raise ValueError("Eksik değerlendirme.")

                    cur.execute("""
                        DELETE FROM wishlist
                        WHERE user_id = %s AND place_id = %s
                    """, (current_user_id(), place_id))

            flash("Ziyaret ve değerlendirme kaydedildi.", "success")

            return redirect(
                url_for("place_detail", place_id=place_id)
            )

        except (ValueError, InvalidOperation, KeyError, Error):
            flash(
                "Kayıt yapılamadı. Tarihleri ve puanları kontrol et.",
                "error"
            )

    return render_template(
        "review.html",
        place=place,
        visit=visit,
        review=review,
        purposes=purposes,
        criteria=criteria,
        saved_ratings=saved_ratings,
        today=date.today().isoformat()
    )


# ==========================================
# ZIYARET VE DEGERLENDIRME SILME
# ==========================================

@app.route("/visit/<int:place_id>/delete", methods=["POST"])
@login_required
def delete_visit(place_id):
    visible_place(place_id)

    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute("""
                SELECT EXISTS (
                    SELECT 1
                    FROM visits v
                    JOIN cities c ON c.place_id = v.place_id
                    WHERE v.user_id = %s
                      AND c.country_id = %s

                    UNION ALL

                    SELECT 1
                    FROM visits v
                    JOIN landmarks l ON l.place_id = v.place_id
                    WHERE v.user_id = %s
                      AND l.city_id = %s
                ) AS has_children
            """, (
                current_user_id(), place_id,
                current_user_id(), place_id
            ))

            if cur.fetchone()["has_children"]:
                flash(
                    "Bağlı alt ziyaretler bulunduğu için bu ziyaret silinemez.",
                    "error"
                )
            else:
                cur.execute("""
                    DELETE FROM visits
                    WHERE user_id = %s AND place_id = %s
                """, (current_user_id(), place_id))

                flash("Ziyaret silindi.", "success")

    return redirect(
        url_for("place_detail", place_id=place_id)
    )


# ==========================================
# FAVORILER
# ==========================================

@app.route("/favorite/<int:place_id>", methods=["POST"])
@login_required
def toggle_favorite(place_id):
    visible_place(place_id)

    params = (current_user_id(), place_id)

    try:
        with get_connection() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    DELETE FROM favorites
                    WHERE user_id = %s AND place_id = %s
                """, params)

                if cur.rowcount == 0:
                    cur.execute("""
                        INSERT INTO favorites (user_id, place_id)
                        VALUES (%s, %s)
                    """, params)

                    flash("Favorilere eklendi.", "success")
                else:
                    flash("Favorilerden çıkarıldı.", "success")

    except Error:
        flash(
            "Ziyaret edilmemiş yer favorilere eklenemez.",
            "error"
        )

    return redirect(
        url_for("place_detail", place_id=place_id)
    )


# ==========================================
# ISTEK LISTESI
# ==========================================

@app.route("/wishlist/<int:place_id>", methods=["POST"])
@login_required
def toggle_wishlist(place_id):
    visible_place(place_id)

    params = (current_user_id(), place_id)

    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute("""
                DELETE FROM wishlist
                WHERE user_id = %s AND place_id = %s
            """, params)

            if cur.rowcount == 0:
                cur.execute("""
                    SELECT 1 FROM visits
                    WHERE user_id = %s AND place_id = %s
                """, params)

                if cur.fetchone():
                    flash("Bu yeri zaten ziyaret ettin.", "error")
                else:
                    cur.execute("""
                        INSERT INTO wishlist (user_id, place_id)
                        VALUES (%s, %s)
                    """, params)

                    flash("İstek listesine eklendi.", "success")
            else:
                flash("İstek listesinden çıkarıldı.", "success")

    return redirect(
        url_for("place_detail", place_id=place_id)
    )


# ==========================================
# KULLANICI PROFILI
# ==========================================

@app.route("/profile/<username>")
def profile(username):
    user = fetch_one("""
        SELECT
            u.user_id,
            u.username,
            u.created_at,
            pr.display_name,
            pr.bio
        FROM users u
        LEFT JOIN profiles pr ON u.user_id = pr.user_id
        WHERE u.username = %s
    """, (username,))

    if not user:
        abort(404)

    user_id = user["user_id"]

    statistics = fetch_one("""
        SELECT * FROM get_user_statistics(%s)
    """, (user_id,))

    visits = fetch_all("""
        SELECT
            p.place_id,
            p.name,
            p.place_type,
            v.first_visit_date,
            v.last_visit_date,
            v.is_automatic,
            ROUND(AVG(rt.score), 2) AS score
        FROM visits v
        JOIN places p ON p.place_id = v.place_id
        LEFT JOIN reviews r ON r.visit_id = v.visit_id
        LEFT JOIN ratings rt ON rt.review_id = r.review_id
        WHERE v.user_id = %s
          AND (p.is_approved = TRUE OR %s = %s)
        GROUP BY v.visit_id, p.place_id
        ORDER BY v.last_visit_date DESC
    """, (user_id, user_id, current_user_id()))

    favorites = fetch_all("""
        SELECT p.place_id, p.name, p.place_type
        FROM favorites f
        JOIN places p ON p.place_id = f.place_id
        WHERE f.user_id = %s
          AND (p.is_approved = TRUE OR %s = %s)
        ORDER BY f.added_at DESC
    """, (user_id, user_id, current_user_id()))

    wishlist = fetch_all("""
        SELECT p.place_id, p.name, p.place_type
        FROM wishlist w
        JOIN places p ON p.place_id = w.place_id
        WHERE w.user_id = %s
          AND (p.is_approved = TRUE OR %s = %s)
        ORDER BY w.added_at DESC
    """, (user_id, user_id, current_user_id()))

    return render_template(
        "profile.html",
        user=user,
        statistics=statistics,
        visits=visits,
        favorites=favorites,
        wishlist=wishlist
    )


@app.route("/profile/edit", methods=["POST"])
@login_required
def edit_profile():
    display_name = request.form["display_name"].strip()
    bio = request.form.get("bio", "").strip()

    if not display_name or len(display_name) > 100 or len(bio) > 500:
        flash("Profil bilgileri geçersiz.", "error")
    else:
        execute("""
            INSERT INTO profiles (user_id, display_name, bio)
            VALUES (%s, %s, %s)
            ON CONFLICT (user_id)
            DO UPDATE SET
                display_name = EXCLUDED.display_name,
                bio = EXCLUDED.bio
        """, (current_user_id(), display_name, bio))

        flash("Profil güncellendi.", "success")

    return redirect(
        url_for("profile", username=session["username"])
    )


# ==========================================
# YER KARSILASTIRMA
# ==========================================

@app.route("/compare")
def compare():
    all_places = fetch_all("""
        SELECT place_id, name, place_type
        FROM places
        WHERE is_approved = TRUE
        ORDER BY name
    """)

    first_id = request.args.get("first", type=int)
    second_id = request.args.get("second", type=int)

    first = None
    second = None
    results = []
    personal_results = []

    if first_id and second_id:
        first = visible_place(first_id)
        second = visible_place(second_id)

        if first_id == second_id:
            flash("İki farklı yer seçmelisin.", "error")

        elif first["place_type"] != second["place_type"]:
            flash("Aynı türdeki yerleri karşılaştırmalısın.", "error")

        else:
            results = fetch_all("""
                SELECT * FROM compare_places(%s, %s)
            """, (first_id, second_id))

            if current_user_id():
                personal_results = fetch_all("""
                    SELECT
                        rc.name AS criterion_name,
                        MAX(rt.score) FILTER (
                            WHERE v.place_id = %s
                        ) AS place_1_score,
                        MAX(rt.score) FILTER (
                            WHERE v.place_id = %s
                        ) AS place_2_score
                    FROM ratings rt
                    JOIN rating_criteria rc
                        ON rc.criterion_id = rt.criterion_id
                    JOIN reviews r
                        ON r.review_id = rt.review_id
                    JOIN visits v
                        ON v.visit_id = r.visit_id
                    WHERE v.user_id = %s
                      AND v.place_id IN (%s, %s)
                    GROUP BY rc.criterion_id, rc.name
                    ORDER BY rc.criterion_id
                """, (
                    first_id,
                    second_id,
                    current_user_id(),
                    first_id,
                    second_id
                ))

    return render_template(
        "compare.html",
        places=all_places,
        first=first,
        second=second,
        results=results,
        personal_results=personal_results
    )


# ==========================================
# YENI YER EKLEME
# ==========================================

@app.route("/places/add", methods=["GET", "POST"])
@login_required
def add_place():
    continents = fetch_all("""
        SELECT * FROM continents ORDER BY name
    """)

    countries = fetch_all("""
        SELECT p.place_id, p.name
        FROM countries c
        JOIN places p ON p.place_id = c.place_id
        WHERE p.is_approved = TRUE
        ORDER BY p.name
    """)

    cities = fetch_all("""
        SELECT p.place_id, p.name
        FROM cities c
        JOIN places p ON p.place_id = c.place_id
        WHERE p.is_approved = TRUE
        ORDER BY p.name
    """)

    landmark_types = fetch_all("""
        SELECT * FROM landmark_types ORDER BY name
    """)

    if request.method == "POST":
        name = request.form["name"].strip()
        place_type = request.form["place_type"]
        description = request.form.get("description", "")

        try:
            if not name or len(name) > 150:
                raise ValueError("Geçersiz yer adı.")

            if place_type not in PLACE_TYPES:
                raise ValueError("Geçersiz yer türü.")

            with get_connection() as conn:
                with conn.cursor() as cur:
                    cur.execute("""
                        INSERT INTO places (
                            name, place_type, description,
                            created_by, is_approved
                        )
                        VALUES (%s, %s, %s, %s, FALSE)
                        RETURNING place_id
                    """, (
                        name,
                        place_type,
                        description,
                        current_user_id()
                    ))

                    place_id = cur.fetchone()["place_id"]

                    if place_type == "country":
                        iso_code = request.form["iso_code"].upper()

                        if len(iso_code) != 2:
                            raise ValueError("ISO kodu iki karakter olmalı.")

                        cur.execute("""
                            INSERT INTO countries (
                                place_id, continent_id, iso_code
                            )
                            VALUES (%s, %s, %s)
                        """, (
                            place_id,
                            request.form["continent_id"],
                            iso_code
                        ))

                    elif place_type == "city":
                        cur.execute("""
                            INSERT INTO cities (
                                place_id, country_id, is_capital
                            )
                            VALUES (%s, %s, %s)
                        """, (
                            place_id,
                            request.form["country_id"],
                            "is_capital" in request.form
                        ))

                    else:
                        cur.execute("""
                            INSERT INTO landmarks (
                                place_id, city_id, type_id
                            )
                            VALUES (%s, %s, %s)
                        """, (
                            place_id,
                            request.form["city_id"],
                            request.form["type_id"]
                        ))

            flash("Yer eklendi. Yönetici onayı bekleniyor.", "success")

            return redirect(
                url_for("place_detail", place_id=place_id)
            )

        except (Error, ValueError, KeyError):
            flash("Yer eklenemedi. Bilgileri kontrol et.", "error")

    return render_template(
        "add_place.html",
        continents=continents,
        countries=countries,
        cities=cities,
        landmark_types=landmark_types
    )


# ==========================================
# YONETICI PANELI
# ==========================================

@app.route("/admin")
@admin_required
def admin():
    pending = fetch_all("""
        SELECT
            p.place_id,
            p.name,
            p.place_type,
            u.username
        FROM places p
        LEFT JOIN users u ON u.user_id = p.created_by
        WHERE p.is_approved = FALSE
        ORDER BY p.place_id DESC
    """)

    return render_template(
        "admin.html",
        pending=pending
    )


@app.route("/admin/approve/<int:place_id>", methods=["POST"])
@admin_required
def approve_place(place_id):
    execute("""
        UPDATE places
        SET is_approved = TRUE
        WHERE place_id = %s
    """, (place_id,))

    flash("Yer onaylandı.", "success")
    return redirect(url_for("admin"))


@app.route("/admin/reject/<int:place_id>", methods=["POST"])
@admin_required
def reject_place(place_id):
    try:
        with get_connection() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT place_type
                    FROM places
                    WHERE place_id = %s
                      AND is_approved = FALSE
                    FOR UPDATE
                """, (place_id,))

                place = cur.fetchone()

                if not place:
                    abort(404)

                tables = {
                    "country": "countries",
                    "city": "cities",
                    "landmark": "landmarks"
                }

                table = tables[place["place_type"]]

                cur.execute(
                    f"DELETE FROM {table} WHERE place_id = %s",
                    (place_id,)
                )

                cur.execute("""
                    DELETE FROM places
                    WHERE place_id = %s
                """, (place_id,))

        flash("Yer önerisi silindi.", "success")

    except Error:
        flash(
            "Bağlı kayıtlar nedeniyle yer silinemedi.",
            "error"
        )

    return redirect(url_for("admin"))


if __name__ == "__main__":
    app.run(debug=True)