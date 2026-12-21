class Messages {
    fun check(size: Int) {
        if (size < 0) throw IllegalArgumentException("Invalid input")
        if (size > 10) throw IllegalStateException("ERR_TOO_BIG")
        if (size == 9) throw IllegalStateException("")
        if (size == 8) error("failed")
        logger.error("Something went wrong")
        logger.error("failed {}", size)
        logger.error("failed $size")
        throw IllegalStateException("size must be between 0 and 10; lower --size")
    }
}
