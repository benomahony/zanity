import java.sql.Statement

class SqlBuiltKt {
    fun concatenated(statement: Statement, name: String) {
        statement.executeQuery("SELECT * FROM users WHERE name = '" + name + "'")
    }

    fun templated(statement: Statement, id: Int) {
        statement.executeUpdate("DELETE FROM users WHERE id = $id")
    }

    fun templatedExpression(statement: Statement, user: User) {
        statement.execute("DELETE FROM users WHERE id = ${user.id}")
    }

    fun fixed(statement: Statement) {
        statement.executeQuery("SELECT * FROM users")
    }

    fun parameterised(statement: java.sql.Connection, name: String) {
        statement.prepareStatement("SELECT * FROM users WHERE name = ?")
    }

    fun unrelated(builder: QueryBuilder, name: String) {
        builder.where("name = '" + name + "'")
    }
}
