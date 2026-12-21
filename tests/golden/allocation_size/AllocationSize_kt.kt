import java.nio.ByteBuffer

private const val FIXED_SIZE = 4096
private const val MAX_SIZE = 4096

fun reserve(size: Int): ByteBuffer {
    return ByteBuffer.allocate(size)
}

fun zeroed(count: Int): ByteArray = ByteArray(count)

fun fixed(size: Int): ByteBuffer {
    return ByteBuffer.allocate(FIXED_SIZE)
}

fun bounded(size: Int): ByteBuffer {
    val boundedSize = minOf(size, MAX_SIZE)
    return ByteBuffer.allocate(boundedSize)
}
