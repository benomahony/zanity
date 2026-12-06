def find_customer(db, email):
    return db.execute(
        "SELECT name FROM customer WHERE email = '" + email + "'"
    ).fetchone()
