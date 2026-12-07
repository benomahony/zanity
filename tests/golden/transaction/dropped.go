package lifetime

import (
	"context"
	"database/sql"
)

func bare(db *sql.DB) {
	db.Begin()
}

func rejected(ctx context.Context, db *sql.DB) error {
	_, err := db.BeginTx(ctx, nil)
	return err
}

func assigned(ctx context.Context, db *sql.DB) error {
	var err error
	_, err = db.BeginTx(ctx, nil)
	return err
}

func deferredCleanup(ctx context.Context, db *sql.DB) error {
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	return tx.Commit()
}

func transfer(db *sql.DB) (*sql.Tx, error) {
	return db.Begin()
}

type custom struct{}

func (custom) Begin() {}

func shadow(db *sql.DB) {
	{
		db := custom{}
		db.Begin()
	}
}

func doesNotStart(tx *sql.Tx) error {
	return tx.Rollback()
}
