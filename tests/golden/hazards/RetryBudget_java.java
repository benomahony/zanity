class RetryBudget {
    Object unbounded(dev.failsafe.function.CheckedSupplier<Object> operation) {
        return dev.failsafe.Failsafe.with(
            dev.failsafe.RetryPolicy.builder().withMaxAttempts(-1).build()
        ).get(operation);
    }

    Object duration(dev.failsafe.function.CheckedSupplier<Object> operation) {
        return dev.failsafe.Failsafe.with(
            dev.failsafe.RetryPolicy.builder().withMaxAttempts(-1).withMaxDuration(java.time.Duration.ofSeconds(1)).build()
        ).get(operation);
    }

    Object attempts(dev.failsafe.function.CheckedSupplier<Object> operation) {
        return dev.failsafe.Failsafe.with(
            dev.failsafe.RetryPolicy.builder().withMaxAttempts(3).build()
        ).get(operation);
    }

    Object composed(dev.failsafe.function.CheckedSupplier<Object> operation) {
        return dev.failsafe.Failsafe.with(
            dev.failsafe.Timeout.of(java.time.Duration.ofSeconds(1)),
            dev.failsafe.RetryPolicy.builder().withMaxAttempts(-1).build()
        ).get(operation);
    }

    Object inherited(dev.failsafe.RetryPolicy<Object> policy, dev.failsafe.function.CheckedSupplier<Object> operation) {
        return dev.failsafe.Failsafe.with(policy).get(operation);
    }
}
