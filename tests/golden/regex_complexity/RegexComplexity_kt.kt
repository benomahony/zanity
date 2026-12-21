import java.util.regex.Pattern

val dangerous = Regex("([a-z]+)+$")
val dangerousRaw = Pattern.compile("""(\d+)*x""")
val safe = Regex("(?:ab+)+$")
val unrelated = Compile("([a-z]+)+$")
