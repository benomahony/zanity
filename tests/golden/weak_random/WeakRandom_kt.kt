class WeakRandom {
    fun token(): Double {
        return Math.random()
    }

    fun safeToken(random: java.security.SecureRandom): Int {
        return random.nextInt()
    }
}
