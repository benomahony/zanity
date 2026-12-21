import java.beans.XMLDecoder
import java.io.ByteArrayInputStream
import java.io.ObjectInputStream
import org.yaml.snakeyaml.Yaml

class Deserializer {
    fun flaggedStream(bytes: ByteArray): Any {
        return ObjectInputStream(ByteArrayInputStream(bytes)).readObject()
    }

    fun flaggedXml(bytes: ByteArray): Any {
        return XMLDecoder(ByteArrayInputStream(bytes)).readObject()
    }

    fun flaggedYaml(text: String): Any {
        return Yaml().load(text)
    }

    fun quiet(text: String): String {
        return text.trim()
    }
}
