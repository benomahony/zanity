import javax.xml.parsers.DocumentBuilderFactory

fun configure(factory: DocumentBuilderFactory) {
    factory.setExpandEntityReferences(true)
    factory.setExpandEntityReferences(false)
    factory.setFeature("http://xml.org/sax/features/external-general-entities", true)
    factory.setFeature("http://xml.org/sax/features/external-general-entities", false)
    factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", false)
    factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true)
}
