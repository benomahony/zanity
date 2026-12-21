import kotlin.random.Random

fun fixedSeedKotlin(): Int {
    val generator = Random(42)
    return generator.nextInt()
}

fun fixedSeedJava(): Long {
    val generator = java.util.Random(7L)
    return generator.nextLong()
}

fun runtimeSeed(seed: Long): Int {
    val generator = Random(seed)
    return generator.nextInt()
}

fun defaultSeed(): Int {
    val generator = Random.Default
    return generator.nextInt()
}
