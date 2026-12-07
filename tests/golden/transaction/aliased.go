package lifetime

import dbapi "database/sql"

func fromAlias(connection *dbapi.DB) error {
	_, err := connection.Begin()
	return err
}

func unrelated(connection custom) {
	connection.Begin()
}
