# Runaway

[English](README.md) | [Türkçe](README.tr.md)

A personal world atlas for discovering, recording and rating countries, cities and landmarks.

Runaway is a place-oriented social diary inspired by the concept of Letterboxd. Rather than planning trips, it focuses on documenting visited places, sharing experiences and building a personal travel history.

**Current version:** v0.9.0-beta

## Features

- Browse countries, cities and landmarks in poster, list and map views.
- Record visits with dates, purposes and personal notes.
- Rate places using predefined evaluation criteria.
- Write and update public reviews.
- Compare places using personal and community ratings.
- Maintain favorites and a travel wishlist.
- Build a personal passport with visit statistics and an interactive world map.
- Automatically register parent locations when visiting a city or landmark.
- Submit new places through an administrator approval system.

## Screenshots

### Home

![Home](docs/screenshots/home.png)

### Atlas

![Atlas](docs/screenshots/atlas.png)

| Personal Passport | Personal World Map |
|---|---|
| ![Passport](docs/screenshots/passport.png) | ![World Map](docs/screenshots/map.png) |

| Rating Criteria | Place Comparison |
|---|---|
| ![Rating Criteria](docs/screenshots/deatils.png) | ![Comparison](docs/screenshots/comparison.png) |

## Technology Stack

| Component | Technology |
|---|---|
| Backend | Python, Flask |
| Database | PostgreSQL 17 |
| Database Driver | Psycopg 3 |
| Frontend | HTML, CSS, JavaScript, Jinja2 |
| Maps | Leaflet, OpenStreetMap |
| Geographic Data | Wikidata |
| Photography | Wikimedia Commons |
| Database Modeling | Draw.io |

The project follows a Database-First approach and uses SQL directly instead of an ORM.

## Database

The relational database consists of 15 tables, four application-level database functions and four triggers.

### Dataset

| Data | Count |
|---|---:|
| Continents | 7 |
| Countries | 40 |
| Cities | 180 |
| Landmarks | 110 |
| Total Places | 330 |
| Place Photographs | 286 |
| Geographic Coordinates | 309 |
| Rating Criteria | 16 |

### Database Functions

| Function | Purpose |
|---|---|
| `get_place_score` | Calculates community ratings for a place. |
| `get_user_statistics` | Returns personal visit and activity statistics. |
| `get_country_city_score` | Calculates a country score based on its rated cities. |
| `compare_places` | Compares two places across rating criteria. |

### Triggers

| Trigger | Purpose |
|---|---|
| `update_review_timestamp` | Updates review modification timestamps. |
| `validate_favorite` | Prevents unvisited places from being added to favorites. |
| `validate_rating_criterion` | Validates rating criteria against place types. |
| `auto_parent_visit` | Automatically registers parent location visits. |

### Entity-Relationship Diagram

The database uses a shared primary key structure to represent the specialization of places into countries, cities and landmarks.

[View the full ER diagram](docs/runaway_er.svg)

![Entity-Relationship Diagram](docs/runaway_er.png)

## Installation

### Requirements

- Python 3.13 or a compatible version
- PostgreSQL 17
- Git

### 1. Clone the repository

```bash
git clone https://github.com/bed1rhan/Runaway.git
cd Runaway
```

### 2. Create a virtual environment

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

### 3. Install dependencies

```bash
pip install -r requirements.txt
```

### 4. Create the database

```bash
psql -U postgres -d postgres -c "CREATE DATABASE runaway;"
psql -U postgres -d runaway -v ON_ERROR_STOP=1 --single-transaction -f database/runaway.sql
```

If PostgreSQL is not available in your system PATH, use the full path to the psql executable.

### 5. Configure environment variables

Copy `.env.example` to `.env` and configure your PostgreSQL connection.

```dotenv
DB_HOST=localhost
DB_PORT=5432
DB_NAME=runaway
DB_USER=postgres
DB_PASSWORD=your_postgresql_password
SECRET_KEY=your_generated_secret_key
```

Generate a secret key using:

```bash
python -c "import secrets; print(secrets.token_hex(32))"
```

### 6. Configure demo accounts (optional)

The database includes three demo accounts. Their original credentials are not distributed.

To set local passwords for these accounts:

```bash
python setup_users.py
```

Alternatively, register a new account through the application.

### 7. Run the application

```bash
python app.py
```

Open http://127.0.0.1:5000 in your browser.

The Flask development server is intended for local development, not production deployment.

## Project Structure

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

## Testing

The beta version was evaluated through 43 manual functional tests covering:

- User authentication
- Search and filtering
- Create, read, update and delete operations
- Database functions and triggers
- Referential integrity
- Administrator operations
- Data persistence

All 43 functional tests passed.

The distributed SQL backup was also successfully restored into a separate PostgreSQL database.

## Known Limitations

- Some places do not have photographs or geographic coordinates.
- Geographic matches and photographs have not been exhaustively verified.
- The current dataset is limited to 330 places.
- The application interface is currently in Turkish.
- Map tiles and some external resources require an internet connection.
- Production deployment, security auditing and large-scale performance testing are outside the current beta scope.

## Data Sources and Attribution

- [Wikidata](https://www.wikidata.org/) — Geographic metadata.
- [Wikimedia Commons](https://commons.wikimedia.org/) — Place photographs.
- [OpenStreetMap](https://www.openstreetmap.org/copyright) — Map data.
- [Leaflet](https://leafletjs.com/) — Interactive map library.
- [Geo Countries](https://github.com/datasets/geo-countries) — Country boundaries.

Individual photograph sources, authors and licenses are documented in [image_credits.csv](docs/image_credits.csv).

Photographs may have been resized or converted to JPEG. Third-party assets remain subject to their respective licenses.


## Author

Bedirhan Bayram

[GitHub](https://github.com/bed1rhan)

---


<div align="center">
  <strong>AXOLOTL TECHNOLOGY</strong><br>
  by Bedirhan Bayram<br>
  © 2026
</div>