
from getpass import getpass
from werkzeug.security import generate_password_hash
from db import get_connection


with get_connection() as conn:
    with conn.cursor() as cur:

        for username in ["bedirhan", "gezgin01", "gezgin02"]:

            while True:
                password = getpass(
                    f"{username} için şifre belirle: "
                )

                if len(password) >= 8:
                    break

                print("Şifre en az 8 karakter olmalı.")

            password_hash = generate_password_hash(password)

            cur.execute("""
                UPDATE users
                SET password_hash = %s
                WHERE username = %s
            """, (password_hash, username))

            print(f"{username}: Şifre güncellendi.")

print("Bütün test kullanıcıları hazır.")