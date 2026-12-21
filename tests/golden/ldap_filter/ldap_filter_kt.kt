import org.springframework.ldap.core.ContextMapper
import org.springframework.ldap.core.LdapTemplate

class LdapFilterKt {
    fun findOne(template: LdapTemplate, base: String, filter: String, mapper: ContextMapper<String>) {
        template.searchForObject(base, filter, mapper)
    }

    fun findContext(template: LdapTemplate, base: String, filter: String) {
        template.searchForContext(base, filter)
    }

    fun fixed(template: LdapTemplate, base: String, filter: String) {
        template.searchForContext(base, "(uid=service)")
    }

    fun localFilter(template: LdapTemplate, base: String) {
        val filter = "(uid=service)"
        template.searchForContext(base, filter)
    }

    fun indexSearch(index: SearchIndex, query: String, limit: Int) {
        index.search(query, limit)
    }
}
